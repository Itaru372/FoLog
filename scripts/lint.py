#!/usr/bin/env python3
"""Repository lints that need no build.

copy   Words shown in the app: no exclamation marks, no emoji, nothing longer than
       COPY_LIMIT characters. Strings that already broke a rule are listed in
       scripts/lint-baseline.json; a new one fails.
docs   Every file a Markdown document points at exists.
dev    Every launch argument a scripts/dev.sh preset uses is read by the app.
loop   The AI sampling loop clears its task handle only when the task itself ends.
i18n   Strict English/Japanese localization separation and String Catalog integrity.
jev    Every user-facing string must have a Jev youth-fit approval hash in
       scripts/jev-approved-copy.json (verified via scripts/jev_copy_gate.py).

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
EN_COPY_LIMIT = 90
LONG_COPY_PREFIXES = ("privacy.", "support.")
APP_SOURCES = ("FoLog", "FoLogWidgets")
CATALOGS = (
    "FoLog/Resources/Localizable.xcstrings",
    "FoLog/Resources/InfoPlist.xcstrings",
    "FoLog/Resources/AppShortcuts.xcstrings",
)
DOC_ROOTS = ("docs/", "scripts/", "FoLog/", "FoLogTests/", "FoLogUITests/", "FoLogWidgets/", "Native/", "supabase/", "web/")

LITERAL = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
JAPANESE = re.compile(r"[\u3040-\u30ff\u4e00-\u9fff]")
JAPANESE_STRICT = re.compile(r"[\u3040-\u30ff\u4e00-\u9fff\u3000-\u303f\uff01-\uff5e]")
EMOJI = re.compile(r"[\U0001F300-\U0001FAFF\u2600-\u27BF\u2B50\u2B55]")
LATIN_WORD = re.compile(r"[A-Za-z]{2,}")
FORMAT_SPEC = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|u|f|@|%)")
PLACEHOLDER_STRIP = re.compile(r"\$\{[A-Za-z0-9_]+\}|%(?:\d+\$)?(?:lld|ld|d|u|f|@|%)")

# Approved proper nouns and common abbreviations allowed inside Japanese UI strings.
ALLOWED_JA_LATIN = {
    "FoLog", "iPhone", "iPad", "iOS", "iPadOS", "Siri", "AI", "QR", "Wi", "Fi", "BGM",
    "Supabase", "Vercel", "Hugging", "Face", "Dynamic", "Island",
    "IP", "SDK", "GB", "MB", "KB", "LFM", "VL", "llama", "cpp", "MLX", "Swift", "LM", "MIT",
}
ALLOWED_JA_PHRASES = (
    "Wi-Fi", "Hugging Face", "Dynamic Island", "MLX Swift LM", "MLX Swift", "LFM3-VL-2B", "llama.cpp",
)
KNOWN_ERROR_PREFIXES = ("SocialError.", "WebAuthenticationError.", "ClipError.", "ModelInstallError.", "LFMError.", "ScheduleError.", "VideoShareError.", "known.")


def tracked(*patterns):
    out = subprocess.run(["git", "-C", str(ROOT), "ls-files", "--cached", "--others", "--exclude-standard", *patterns],
                         capture_output=True, text=True, check=True).stdout
    return sorted(p for p in set(out.splitlines()) if (ROOT / p).is_file())


def without_interpolation(text):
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


def find_localized_calls(line):
    calls = []
    pos = 0
    marker = 'String(localized: "'
    while True:
        start = line.find(marker, pos)
        if start == -1:
            break
        i = start + len(marker)
        depth = 0
        while i < len(line):
            if line.startswith("\\(", i):
                depth += 1
                i += 2
                continue
            ch = line[i]
            if ch == "\\" and i + 1 < len(line):
                i += 2
                continue
            if depth > 0:
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                i += 1
                continue
            if ch == '"':
                calls.append(line[start + len(marker):i])
                pos = i + 1
                break
            i += 1
        else:
            break
    return calls


def interpolation_to_token(text):
    out, i = [], 0
    while i < len(text):
        if text.startswith("\\(", i):
            depth, j = 1, i + 2
            while j < len(text) and depth > 0:
                if text[j] == "(":
                    depth += 1
                elif text[j] == ")":
                    depth -= 1
                j += 1
            out.append("\x00")
            i = j
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def iter_localized_values(entry, lang):
    loc = entry.get("localizations", {}).get(lang)
    if not loc:
        return []
    if "stringUnit" in loc:
        return [(lang, loc["stringUnit"].get("value", ""), loc["stringUnit"].get("state", ""))]
    plural = loc.get("variations", {}).get("plural", {})
    return [
        (f"{lang}.{form}", item["stringUnit"].get("value", ""), item["stringUnit"].get("state", ""))
        for form, item in sorted(plural.items())
        if "stringUnit" in item
    ]


def bad_ja_latin(text):
    cleaned = PLACEHOLDER_STRIP.sub(" ", text)
    for phrase in ALLOWED_JA_PHRASES:
        cleaned = cleaned.replace(phrase, " ")
    return [w for w in LATIN_WORD.findall(cleaned) if w not in ALLOWED_JA_LATIN]


def spec_signature(text):
    specs = [s for s in FORMAT_SPEC.findall(text) if s != "%%"]
    normalized = []
    for s in specs:
        s = re.sub(r"^%\d+\$", "%", s)
        normalized.append(s)
    return sorted(normalized)


def copy_findings():
    found = []
    for rel in CATALOGS:
        path = ROOT / rel
        if not path.exists():
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        for key, entry in sorted(data.get("strings", {}).items()):
            is_long_doc = key.startswith(LONG_COPY_PREFIXES)
            for variant, value, _ in iter_localized_values(entry, "ja"):
                if "!" in value or "！" in value:
                    found.append(("copy", rel, f"exclamation mark ({variant})", key))
                if EMOJI.search(value):
                    found.append(("copy", rel, f"emoji ({variant})", key))
                if not is_long_doc and len(value) > COPY_LIMIT:
                    found.append(("copy", rel, f"longer than {COPY_LIMIT} characters ({variant})", key))
            for variant, value, _ in iter_localized_values(entry, "en"):
                if "!" in value or "！" in value:
                    found.append(("copy", rel, f"exclamation mark ({variant})", key))
                if EMOJI.search(value):
                    found.append(("copy", rel, f"emoji ({variant})", key))
                if not is_long_doc and len(value) > EN_COPY_LIMIT:
                    found.append(("copy", rel, f"longer than {EN_COPY_LIMIT} characters ({variant})", key))
    return found


def i18n_findings():
    found = []
    app_files = tracked(*[f"{d}/**/*.swift" for d in APP_SOURCES], *[f"{d}/*.swift" for d in APP_SOURCES])

    # 1. Swift source rules: no hardcoded Japanese, no Locale(identifier:), no raw error.localizedDescription.
    localized_calls = []
    shortcut_phrases = []
    for path in app_files:
        for lineno, line in enumerate((ROOT / path).read_text(encoding="utf-8").splitlines(), 1):
            stripped = line.lstrip()
            if stripped.startswith("//") or "l10n-ignore" in line:
                continue
            if "Locale(identifier:" in line:
                found.append(("i18n", path, "hardcoded Locale(identifier:)", f"L{lineno}: {stripped[:80]}"))
            for literal in LITERAL.findall(line):
                shown = without_interpolation(literal)
                if JAPANESE_STRICT.search(shown):
                    found.append(("i18n", path, "hardcoded Japanese literal", f"L{lineno}: {literal[:80]}"))
            for match in re.finditer(r"([A-Za-z0-9_.()]+)\.localizedDescription\b", line):
                receiver = match.group(1)
                if not any(receiver.startswith(p) or receiver == p.rstrip(".") for p in KNOWN_ERROR_PREFIXES):
                    found.append(("i18n", path, "raw error.localizedDescription", f"L{lineno}: {receiver}.localizedDescription"))
            for literal in find_localized_calls(line):
                localized_calls.append((path, lineno, literal))
            if path == "FoLog/App/FoLogIntents.swift" and "applicationName" in line:
                for literal in LITERAL.findall(line):
                    shortcut_phrases.append(literal.replace("\\(.applicationName)", "${applicationName}"))

    # 2. String Catalog integrity & strict separation.
    localizable_keys = set()
    shortcuts_keys = set()
    for rel in CATALOGS:
        path = ROOT / rel
        if not path.exists():
            found.append(("i18n", rel, "missing catalog", rel))
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        if data.get("sourceLanguage") != "en":
            found.append(("i18n", rel, "sourceLanguage must be en", str(data.get("sourceLanguage"))))
        strings = data.get("strings", {})
        if rel.endswith("Localizable.xcstrings"):
            localizable_keys = set(strings.keys())
        if rel.endswith("AppShortcuts.xcstrings"):
            shortcuts_keys = set(strings.keys())
        for key, entry in sorted(strings.items()):
            en_vals = iter_localized_values(entry, "en")
            ja_vals = iter_localized_values(entry, "ja")
            if not en_vals:
                found.append(("i18n", rel, "missing en localization", key))
            if not ja_vals:
                found.append(("i18n", rel, "missing ja localization", key))
            for variant, val, state in en_vals:
                if not val.strip():
                    found.append(("i18n", rel, f"empty {variant} value", key))
                if state != "translated":
                    found.append(("i18n", rel, f"untranslated {variant} state={state}", key))
                if JAPANESE_STRICT.search(val):
                    found.append(("i18n", rel, f"Japanese leaked into {variant}", key))
            for variant, val, state in ja_vals:
                if not val.strip():
                    found.append(("i18n", rel, f"empty {variant} value", key))
                if state != "translated":
                    found.append(("i18n", rel, f"untranslated {variant} state={state}", key))
                bad = bad_ja_latin(val)
                if bad:
                    found.append(("i18n", rel, f"English leaked into {variant}: {','.join(bad)}", key))
            if en_vals and ja_vals:
                en_sig = spec_signature(en_vals[0][1])
                ja_sig = spec_signature(ja_vals[0][1])
                if en_sig != ja_sig:
                    found.append(("i18n", rel, f"format mismatch en={en_sig} ja={ja_sig}", key))

    # 3. Verify String(localized: "...") literals map to Localizable.xcstrings keys.
    def normalize_key(text):
        text = interpolation_to_token(text).replace("\\n", "\n").replace('\\"', '"')
        return text.replace("%%", "%")

    def normalize_catalog_key(text):
        text = text.replace("%%", "\x01")
        text = re.sub(r"%(?:\d+\$)?(?:lld|ld|d|u|f|@)", "\x00", text)
        return text.replace("\x01", "%")

    catalog_patterns = {normalize_catalog_key(k) for k in localizable_keys}
    for path, lineno, literal in localized_calls:
        if normalize_key(literal) not in catalog_patterns:
            found.append(("i18n", path, "String(localized:) missing from Localizable.xcstrings", f"L{lineno}: {literal[:80]}"))

    # 4. Verify AppShortcuts phrases match AppShortcuts.xcstrings.
    for phrase in shortcut_phrases:
        if phrase not in shortcuts_keys:
            found.append(("i18n", "FoLog/Resources/AppShortcuts.xcstrings", "missing AppShortcut phrase", phrase))

    # 5. Verify web/auth/i18n.js and web/auth/index.html separation & key parity.
    web_i18n = ROOT / "web/auth/i18n.js"
    web_html = ROOT / "web/auth/index.html"
    if web_i18n.exists() and web_html.exists():
        result = subprocess.run(
            ["node", "--input-type=module", "-e", """
import { readFileSync } from 'node:fs';
import { translations } from './web/auth/i18n.js';
const flatten = (o, p = '') => Object.entries(o).reduce((a, [k, v]) => {
  const key = p ? `${p}.${k}` : k;
  return (v && typeof v === 'object') ? Object.assign(a, flatten(v, key)) : (a[key] = v, a);
}, {});
const en = flatten(translations.en), ja = flatten(translations.ja);
const html = readFileSync('./web/auth/index.html', 'utf8');
const htmlKeys = [...html.matchAll(/data-i18n(?:-aria|-busy)?="([^"]+)"/g)].map(m => m[1]);
console.log(JSON.stringify({ en, ja, htmlKeys, htmlLang: /<html lang="([^"]+)">/.exec(html)?.[1] ?? '' }));
"""],
            cwd=str(ROOT), capture_output=True, text=True
        )
        if result.returncode != 0:
            found.append(("i18n", "web/auth/i18n.js", "failed to evaluate i18n.js", result.stderr.strip()[:100]))
        else:
            payload = json.loads(result.stdout)
            en, ja = payload["en"], payload["ja"]
            if payload["htmlLang"] != "en":
                found.append(("i18n", "web/auth/index.html", "default html lang must be en", payload["htmlLang"]))
            for k in sorted(set(en) ^ set(ja)):
                found.append(("i18n", "web/auth/i18n.js", "en/ja key mismatch", k))
            for k, v in sorted(en.items()):
                if JAPANESE_STRICT.search(v):
                    found.append(("i18n", "web/auth/i18n.js", "Japanese leaked into en", k))
            for k, v in sorted(ja.items()):
                bad = bad_ja_latin(v)
                if bad:
                    found.append(("i18n", "web/auth/i18n.js", f"English leaked into ja: {','.join(bad)}", k))
            for k in sorted(set(payload["htmlKeys"])):
                if k not in en or k not in ja:
                    found.append(("i18n", "web/auth/index.html", "missing data-i18n key", k))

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
    path = "FoLog/Services/FocusCoordinator.swift"
    found = []
    if (ROOT / path).exists():
        for line in (ROOT / path).read_text(encoding="utf-8").splitlines():
            if re.search(r"\bsampling\s*=\s*nil\b", line) and "defer" not in line:
                found.append(("loop", path, "the sampling task handle is cleared outside the task's own defer", line.strip()))
    return found


def jev_gate_findings():
    lock_path = ROOT / "scripts" / "jev-approved-copy.json"
    if not lock_path.exists():
        return [("jev-gate", "scripts/jev-approved-copy.json", "missing Jev approval lockfile", "Run: python3 scripts/jev_copy_gate.py verify")]
    try:
        sys.path.insert(0, str(ROOT / "scripts"))
        import jev_copy_gate as jg
    except Exception as exc:
        return [("jev-gate", "scripts/jev_copy_gate.py", "failed to load Jev gate", str(exc))]
    lock = json.loads(lock_path.read_text(encoding="utf-8"))
    approved_map = lock.get("approved", {})
    found = []
    for it in jg.load_all_strings():
        if it["exempt"]:
            continue
        rec = approved_map.get(it["id"])
        if not rec or rec.get("hash") != it["hash"]:
            found.append(("jev-gate", it["catalog"], "unapproved or modified copy (run python3 scripts/jev_copy_gate.py verify)", it["key"]))
    return found


def main():
    findings = copy_findings() + i18n_findings() + doc_findings() + dev_findings() + loop_findings() + jev_gate_findings()
    keys = sorted({f"{kind}|{path}|{rule}|{detail}" for kind, path, rule, detail in findings})
    if "--update-baseline" in sys.argv:
        non_strict = [k for k in keys if not k.startswith(("i18n|", "jev-gate|"))]
        BASELINE.write_text(json.dumps(non_strict, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        print(f"lint: baseline now lists {len(non_strict)} existing non-i18n/non-jev findings")
        return 0
    known = set(json.loads(BASELINE.read_text(encoding="utf-8"))) if BASELINE.exists() else set()
    new = [k for k in keys if k not in known]
    for key in new:
        kind, path, rule, detail = key.split("|", 3)
        print(f"{kind}: {path}: {rule}: {detail[:140]}")
    if new:
        print(f"lint: {len(new)} new finding(s). Fix them; scripts/lint-baseline.json is only for strings that were already there.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
