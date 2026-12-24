#!/usr/bin/env python3
"""Record the live Jev HTML dashboard via headless Brave CDP + ffmpeg.

Zero external Python packages required (pure stdlib WebSocket client for CDP).
Usage:
  python3 scripts/record_jev_dashboard.py \
      --url http://127.0.0.1:8765/ \
      --output work/jev-audit/jev-live-audit.mp4 \
      --duration 25
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
from pathlib import Path

BRAVE_BIN = "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"


class SimpleWS:
    """Minimal RFC 6455 client for local Chrome DevTools Protocol."""

    def __init__(self, ws_url: str) -> None:
        parsed = urllib.parse.urlparse(ws_url)
        host = parsed.hostname or "127.0.0.1"
        port = parsed.port or 80
        path = parsed.path or "/"
        self.sock = socket.create_connection((host, port), timeout=15)
        key = base64.b64encode(os.urandom(16)).decode()
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        )
        self.sock.sendall(req.encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise RuntimeError("WS handshake failed")
            buf += chunk
        self._buf = buf.split(b"\r\n\r\n", 1)[1]
        self._lock = threading.Lock()
        self._msg_id = 0

    def _read_exact(self, n: int) -> bytes:
        while len(self._buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise EOFError("WS closed")
            self._buf += chunk
        out, self._buf = self._buf[:n], self._buf[n:]
        return out

    def send_text(self, text: str) -> None:
        payload = text.encode("utf-8")
        mask = os.urandom(4)
        header = bytearray([0x81])
        n = len(payload)
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", n))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", n))
        header.extend(mask)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        with self._lock:
            self.sock.sendall(bytes(header) + masked)

    def send_cmd(self, method: str, params: dict | None = None) -> int:
        self._msg_id += 1
        cid = self._msg_id
        self.send_text(json.dumps({"id": cid, "method": method, "params": params or {}}))
        return cid

    def recv_json(self) -> dict | None:
        while True:
            hdr = self._read_exact(2)
            opcode = hdr[0] & 0x0F
            masked = bool(hdr[1] & 0x80)
            length = hdr[1] & 0x7F
            if length == 126:
                length = struct.unpack("!H", self._read_exact(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", self._read_exact(8))[0]
            mask = self._read_exact(4) if masked else b""
            payload = self._read_exact(length)
            if masked:
                payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
            if opcode == 0x8:
                return None
            if opcode == 0x9:  # ping -> pong
                continue
            if opcode == 0x1:
                return json.loads(payload.decode("utf-8"))

    def close(self) -> None:
        try:
            self.sock.close()
        except Exception:
            pass


def wait_cdp_ws(debug_port: int, timeout: float = 15.0) -> str:
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{debug_port}/json", timeout=2) as r:
                targets = json.loads(r.read().decode())
                for t in targets:
                    if t.get("type") == "page" and "webSocketDebuggerUrl" in t:
                        return t["webSocketDebuggerUrl"]
        except Exception:
            time.sleep(0.25)
    raise RuntimeError("Brave CDP did not become ready")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--width", type=int, default=1440)
    parser.add_argument("--height", type=int, default=900)
    parser.add_argument("--fps", type=int, default=24)
    parser.add_argument("--max-seconds", type=float, default=60.0)
    parser.add_argument("--settle-seconds", type=float, default=3.5)
    parser.add_argument("--stop-on-done", action="store_true")
    args = parser.parse_args()

    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    debug_port = 9234

    with tempfile.TemporaryDirectory(prefix="jev-rec-") as tmpdir:
        browser = subprocess.Popen(
            [
                BRAVE_BIN,
                "--headless=new",
                f"--remote-debugging-port={debug_port}",
                f"--user-data-dir={tmpdir}/profile",
                f"--window-size={args.width},{args.height}",
                "--force-device-scale-factor=1",
                "--disable-gpu-sandbox",
                "--no-first-run",
                "--no-default-browser-check",
                args.url,
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        frames_dir = Path(tmpdir) / "frames"
        frames_dir.mkdir()
        try:
            ws_url = wait_cdp_ws(debug_port)
            ws = SimpleWS(ws_url)
            ws.send_cmd("Page.enable")
            ws.send_cmd("Runtime.enable")
            ws.send_cmd(
                "Emulation.setDeviceMetricsOverride",
                {"width": args.width, "height": args.height, "deviceScaleFactor": 1, "mobile": False},
            )
            ws.send_cmd("Page.navigate", {"url": args.url})
            time.sleep(0.8)

            # Capture timed screenshots at steady interval for ultra-consistent FPS & zero dropped frames
            interval = 1.0 / args.fps
            start = time.time()
            done_at: float | None = None
            frame_idx = 0
            pending_shots: dict[int, int] = {}
            pending_evals: set[int] = set()
            last_done_check = 0.0
            ws.sock.settimeout(0.05)

            while True:
                now = time.time()
                elapsed = now - start
                if elapsed >= args.max_seconds:
                    break
                if done_at is not None and (now - done_at) >= args.settle_seconds:
                    break

                # Request a screenshot on schedule (keep max 2 in flight)
                target_frame = int(elapsed * args.fps)
                if frame_idx <= target_frame and len(pending_shots) < 2:
                    cid = ws.send_cmd("Page.captureScreenshot", {"format": "jpeg", "quality": 90})
                    pending_shots[cid] = frame_idx
                    frame_idx += 1

                if args.stop_on_done and done_at is None and (now - last_done_check) > 0.5:
                    last_done_check = now
                    eid = ws.send_cmd(
                        "Runtime.evaluate",
                        {"expression": "window.state && window.state.status === 'done'", "returnByValue": True},
                    )
                    pending_evals.add(eid)

                # Drain available CDP responses
                try:
                    for _ in range(8):
                        msg = ws.recv_json()
                        if msg is None:
                            break
                        mid = msg.get("id")
                        if mid in pending_shots:
                            idx = pending_shots.pop(mid)
                            b64 = msg.get("result", {}).get("data")
                            if b64:
                                (frames_dir / f"f_{idx:06d}.jpg").write_bytes(base64.b64decode(b64))
                        elif mid in pending_evals:
                            pending_evals.discard(mid)
                            val = msg.get("result", {}).get("result", {}).get("value")
                            if val is True and done_at is None:
                                done_at = time.time()
                except (TimeoutError, socket.timeout):
                    pass

                time.sleep(max(0.005, interval / 4))

            ws.close()
        finally:
            browser.terminate()
            try:
                browser.wait(timeout=5)
            except Exception:
                browser.kill()

        # Normalize sequential filenames for ffmpeg
        captured = sorted(frames_dir.glob("f_*.jpg"))
        if not captured:
            print("No frames captured", file=sys.stderr)
            return 1
        seq_dir = Path(tmpdir) / "seq"
        seq_dir.mkdir()
        for i, p in enumerate(captured):
            os.link(p, seq_dir / f"{i:06d}.jpg")

        subprocess.run(
            [
                "ffmpeg", "-y",
                "-framerate", str(args.fps),
                "-i", str(seq_dir / "%06d.jpg"),
                "-c:v", "libx264",
                "-pix_fmt", "yuv420p",
                "-crf", "18",
                "-movflags", "+faststart",
                str(out_path),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        print(f"Recorded {len(captured)} frames ({len(captured)/args.fps:.1f}s) -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
