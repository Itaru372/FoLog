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
import select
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

    def _try_pop_frame(self) -> tuple[bool, dict | None]:
        """Pop one complete WebSocket frame from self._buf without blocking.

        Returns (True, message_or_none) when a complete frame was consumed
        (message is None for close frames), or (False, None) when more bytes
        are needed. Non-text control frames other than close are skipped.
        """
        while True:
            buf = self._buf
            if len(buf) < 2:
                return False, None
            opcode = buf[0] & 0x0F
            masked = bool(buf[1] & 0x80)
            length = buf[1] & 0x7F
            offset = 2
            if length == 126:
                if len(buf) < 4:
                    return False, None
                length = struct.unpack("!H", buf[2:4])[0]
                offset = 4
            elif length == 127:
                if len(buf) < 10:
                    return False, None
                length = struct.unpack("!Q", buf[2:10])[0]
                offset = 10
            mask_len = 4 if masked else 0
            frame_end = offset + mask_len + length
            if len(buf) < frame_end:
                return False, None

            mask = buf[offset : offset + 4] if masked else b""
            payload = buf[offset + mask_len : frame_end]
            self._buf = buf[frame_end:]
            if masked:
                payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
            if opcode == 0x8:
                return True, None
            if opcode == 0x1:
                return True, json.loads(payload.decode("utf-8"))
            # Skip ping/pong/binary/other frames and check next buffered frame

    def drain_json(self, wait_until: float, return_on_message: bool = False) -> tuple[list[dict], bool]:
        """Drain available CDP messages without blocking past wait_until.

        When return_on_message is True, returns as soon as at least one message
        is ready so callers blocked on in-flight limits can dispatch immediately.
        Returns (messages, closed).
        """
        messages: list[dict] = []
        while True:
            while True:
                consumed, msg = self._try_pop_frame()
                if not consumed:
                    break
                if msg is None:
                    return messages, True
                messages.append(msg)

            if return_on_message and messages:
                return messages, False

            remaining = max(0.0, wait_until - time.monotonic())
            readable, _, _ = select.select([self.sock], [], [], remaining)
            if not readable:
                return messages, False
            chunk = self.sock.recv(65536)
            if not chunk:
                return messages, True
            self._buf += chunk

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


def build_frame_sequence(frames_by_slot: dict[int, Path], seq_dir: Path, total_slots: int) -> int:
    """Populate sequential 0..total_slots-1 frame links, holding the prior frame on misses."""
    if not frames_by_slot:
        return 0
    ordered = sorted(frames_by_slot.items())
    first_path = ordered[0][1]
    count = max(total_slots, ordered[-1][0] + 1)
    idx = 0
    current = first_path
    for out_i in range(count):
        while idx < len(ordered) and ordered[idx][0] <= out_i:
            current = ordered[idx][1]
            idx += 1
        os.link(current, seq_dir / f"{out_i:06d}.jpg")
    return count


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

            # Capture timed screenshots at steady interval while preserving elapsed duration on misses
            interval = 1.0 / args.fps
            start = time.monotonic()
            max_end = start + args.max_seconds
            done_at: float | None = None
            last_requested_slot = -1
            pending_shots: dict[int, int] = {}
            pending_evals: set[int] = set()
            frames_by_slot: dict[int, Path] = {}
            last_done_check = start - 1.0
            total_elapsed = 0.0

            while True:
                now = time.monotonic()
                elapsed = now - start
                end_deadline = max_end if done_at is None else min(max_end, done_at + args.settle_seconds)
                if now >= end_deadline:
                    total_elapsed = elapsed
                    break

                # Request a screenshot for the current schedule slot (keep max 2 in flight)
                target_slot = int(elapsed * args.fps)
                if target_slot > last_requested_slot and len(pending_shots) < 2:
                    cid = ws.send_cmd("Page.captureScreenshot", {"format": "jpeg", "quality": 90})
                    pending_shots[cid] = target_slot
                    last_requested_slot = target_slot

                if args.stop_on_done and done_at is None and (now - last_done_check) > 0.5:
                    last_done_check = now
                    eid = ws.send_cmd(
                        "Runtime.evaluate",
                        {"expression": "window.state && window.state.status === 'done'", "returnByValue": True},
                    )
                    pending_evals.add(eid)

                # Wait only until the next frame deadline (or return immediately when saturated and a reply arrives)
                next_frame_deadline = start + (last_requested_slot + 1) * interval
                saturated = len(pending_shots) >= 2
                wait_until = min(end_deadline, next_frame_deadline if not saturated else max(now + interval, next_frame_deadline))
                msgs, closed = ws.drain_json(wait_until, return_on_message=saturated)
                for msg in msgs:
                    mid = msg.get("id")
                    if mid in pending_shots:
                        slot = pending_shots.pop(mid)
                        b64 = msg.get("result", {}).get("data")
                        if b64:
                            frame_path = frames_dir / f"f_{slot:06d}.jpg"
                            frame_path.write_bytes(base64.b64decode(b64))
                            frames_by_slot[slot] = frame_path
                    elif mid in pending_evals:
                        pending_evals.discard(mid)
                        val = msg.get("result", {}).get("result", {}).get("value")
                        if val is True and done_at is None:
                            done_at = time.monotonic()
                if closed:
                    total_elapsed = time.monotonic() - start
                    break

            ws.close()
        finally:
            browser.terminate()
            try:
                browser.wait(timeout=5)
            except Exception:
                browser.kill()

        # Normalize sequential filenames for ffmpeg, holding the latest frame for any missed slots
        if not frames_by_slot:
            print("No frames captured", file=sys.stderr)
            return 1
        seq_dir = Path(tmpdir) / "seq"
        seq_dir.mkdir()
        total_slots = max(1, int(round(max(total_elapsed, interval) * args.fps)))
        written_slots = build_frame_sequence(frames_by_slot, seq_dir, total_slots)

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
        print(
            f"Recorded {len(frames_by_slot)} captured / {written_slots} timeline frames "
            f"({written_slots / args.fps:.1f}s) -> {out_path}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
