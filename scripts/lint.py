#!/usr/bin/env python3
"""Repository lints that need no build.

copy   Words shown in the app: no exclamation marks, no emoji, nothing longer than
       COPY_LIMIT characters. Strings that already broke a rule are listed in
       scripts/lint-baseline.json; a new one fails.
docs   Every file a Markdown document points at exists.
dev    Every launch argument a scripts/dev.sh preset uses is read by the app.
loop   The AI sampling loop clears its task handle only when the task itself ends.

usage: scripts/lint.py [--update-baseline]
"""
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "scripts" / "lint-baseline.json"
COPY_LIMIT = 40
APP_SOURCES = ("FoLog", "FoLogWidgets")
DOC_ROOTS = ("docs/", "scripts/", "FoLog/", "FoLogTests/", "FoLogUITests/", "FoLogWidgets/", "Native/", "supabase/", "web/")

LITERAL = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
JAPANESE = re.compile(r"[\u3040-\u30ff\u4e00-\u9fff]")
EMOJI = re.compile(r"[\U0001F300-\U0001FAFF\u2600-\u27BF\u2B50\u2B55]")


def tracked(*patterns):
    out = subprocess.run(["git", "-C", str(ROOT), "ls-files", "--cached", "--others", "--exclude-standard", *patterns],
                         capture_output=True, text=True, check=True).stdout
    return sorted(p for p in set(out.splitlines()) if (ROOT / p).is_file())


def without_interpolation(text):
    # Drops \( … ) including nested parentheses, so code inside a string is not judged as copy.
    out, depth, i = [], 0, 0
    while i < len(text):
        if depth == 0 and text.startswith("\\(", i):
            depth, i = 1, i + 2
            out.append("0")
        elif depth:
            depth += {"(": 1, ")": -1}.get(text[i], 0)
            i += 1
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def copy_findings():
    found = []
    for path in tracked(*[f"{d}/**/*.swift" for d in APP_SOURCES], *[f"{d}/*.swift" for d in APP_SOURCES]):
        for line in (ROOT / path).read_text(encoding="utf-8").splitlines():
            if line.lstrip().startswith("//"):
                continue
            for literal in LITERAL.findall(line):
                shown = without_interpolation(literal)
                if not JAPANESE.search(shown):
                    continue
                if "!" in shown or "！" in shown:
                    found.append(("copy", path, "exclamation mark", literal))
                if EMOJI.search(shown):
                    found.append(("copy", path, "emoji", literal))
                if len(shown) > COPY_LIMIT:
                    found.append(("copy", path, f"longer than {COPY_LIMIT} characters", literal))
    return found


def doc_findings():
    found = []
    everything = set(tracked())
    for path in tracked("*.md"):
        text = (ROOT / path).read_text(encoding="utf-8", errors="ignore")
        cited = set(re.findall(r"\]\(([^)#\s]+)", text))
        cited |= {c for c in re.findall(r"`([^`\s]+)`", text) if c.startswith(DOC_ROOTS) and re.search(r"\.[A-Za-z0-9]+$", c)}
        for cite in sorted(cited):
            if re.match(r"[a-z]+:", cite) or re.search(r"[<>*…{}$]", cite):
                continue
            base = Path(path).parent
            candidates = {Path(cite), base / cite}
            ok = False
            for candidate in candidates:
                parts = []
                for part in candidate.parts:
                    if part == "..":
                        parts and parts.pop()
                    elif part != ".":
                        parts.append(part)
                target = "/".join(parts)
                if target in everything or (ROOT / target).exists():
                    ok = True
            if not ok:
                # A path git ignores (a local build product, a secret file) may be cited without existing here.
                ignored = not cite.startswith("..") and any(
                    subprocess.run(["git", "-C", str(ROOT), "check-ignore", "-q", form], stderr=subprocess.DEVNULL).returncode == 0
                    for form in (cite, cite.rstrip("/") + "/"))
                if not ignored:
                    found.append(("docs", path, "points at a missing file", cite))
    return found


def dev_findings():
    script = (ROOT / "scripts" / "dev.sh").read_text(encoding="utf-8")
    source = "\n".join((ROOT / p).read_text(encoding="utf-8") for p in tracked(*[f"{d}/**/*.swift" for d in APP_SOURCES], *[f"{d}/*.swift" for d in APP_SOURCES]))
    read = set(re.findall(r'"(--[a-z][a-z0-9-]+)"', source))
    body = script.split("preset_args()", 1)[1].split("PRESETS=", 1)[0]
    used = set(re.findall(r"(?<![\w-])(--[a-z][a-z0-9-]+)", body))
    return [("dev", "scripts/dev.sh", "preset uses a launch argument the app does not read", flag) for flag in sorted(used - read)]


def loop_findings():
    # Clearing the handle when the loop is cancelled lets a second loop start while the first is still
    # classifying, so two loops write observations. The task clears it itself, in its defer.
    path = "FoLog/Services/FocusCoordinator.swift"
    found = []
    if (ROOT / path).exists():
        for line in (ROOT / path).read_text(encoding="utf-8").splitlines():
            if re.search(r"\bsampling\s*=\s*nil\b", line) and "defer" not in line:
                found.append(("loop", path, "the sampling task handle is cleared outside the task's own defer", line.strip()))
    return found


def main():
    findings = copy_findings() + doc_findings() + dev_findings() + loop_findings()
    keys = sorted({f"{kind}|{path}|{rule}|{detail}" for kind, path, rule, detail in findings})
    if "--update-baseline" in sys.argv:
        BASELINE.write_text(json.dumps(keys, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        print(f"lint: baseline now lists {len(keys)} existing findings")
        return 0
    known = set(json.loads(BASELINE.read_text(encoding="utf-8"))) if BASELINE.exists() else set()
    new = [k for k in keys if k not in known]
    for key in new:
        kind, path, rule, detail = key.split("|", 3)
        print(f"{kind}: {path}: {rule}: {detail[:100]}")
    if new:
        print(f"lint: {len(new)} new finding(s). Fix them; scripts/lint-baseline.json is only for strings that were already there.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
