#!/usr/bin/env python3
"""Fetch official, revision-pinned weights; verify Hugging Face's LFS SHA-256."""
import hashlib
import json
import os
import shutil
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "FoLog/Resources/Models"
REPO = "LiquidAI/LFM2.5-VL-3B-GGUF"
REVISION = "6f730e9a2c454e8af9adc29db58e638e01e5957f"
FILES = ["LFM2.5-VL-3B-Q4_K_M.gguf", "mmproj-LFM2.5-VL-3B-Q8_0.gguf"]

def main():
    DEST.mkdir(parents=True, exist_ok=True)
    metadata = json.loads(subprocess.check_output(["curl", "--fail", "--location", "--retry", "3", "--max-time", "60", "--silent", "--show-error", f"https://huggingface.co/api/models/{REPO}/revision/{REVISION}?blobs=true"]))
    revision = metadata["sha"]
    if revision != REVISION:
        raise RuntimeError("Unexpected model revision")
    manifest = {"repository": REPO, "revision": revision, "files": []}
    for name in FILES:
        entry = next(item for item in metadata["siblings"] if item["rfilename"] == name)
        expected = entry["lfs"]["sha256"]
        size = entry["lfs"]["size"]
        path = DEST / name
        partial = path.with_suffix(".gguf.partial")
        if not path.exists():
            print(f"Downloading {name}: {size / 1e9:.2f} GB", flush=True)
            subprocess.run(["curl", "--fail", "--location", "--retry", "3", "--continue-at", "-",
                            "--silent", "--show-error", f"https://huggingface.co/{REPO}/resolve/{revision}/{name}",
                            "--output", str(partial)], check=True)
            os.replace(partial, path)
        hasher = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b''):
                hasher.update(chunk)
        digest = hasher.hexdigest()
        if digest != expected or path.stat().st_size != size:
            raise RuntimeError(f"Integrity check failed: {name}; do not bundle this file")
        manifest["files"].append({"name": name, "sha256": digest, "bytes": size})
        print(f"Verified {name}", flush=True)
    license_path = ROOT / "docs/LFM-LICENSE.txt"
    subprocess.run(["curl", "--fail", "--location", "--retry", "3", "--max-time", "60", "--silent", "--show-error", f"https://huggingface.co/{REPO}/resolve/{revision}/LICENSE", "--output", str(license_path)], check=True)
    shutil.copyfile(license_path, ROOT / "FoLog/Resources/LFM-LICENSE.txt")
    (DEST / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")

if __name__ == "__main__":
    main()
