#!/usr/bin/env python3
"""FoLog Jev Youth-Fit Copy Auditor & Gate.

Evaluates FoLog's Japanese and English user-facing strings with TypeSafe's Jev
System One API via Hack Club AI (https://ai.hackclub.com/proxy/v1/jev/systemone).

If Jev is unavailable, use Gemini Decision 2 via the Decisions API.
A rejected rating never triggers fallback. Set GEMINI_API_KEY, GOOGLE_API_KEY
or ~/.config/gemini/api_key (chmod 600) to enable the fallback.

Jev key lookup order:
  1. HACKCLUB_AI_API_KEY environment variable
  2. ~/.config/hackclub-ai/api_key (chmod 600, stored outside git)

Usage:
  python3 scripts/jev_copy_gate.py models                  # List Jev models on Hack Club AI
  python3 scripts/jev_copy_gate.py audit --serve           # Live SSE dashboard + full audit
  python3 scripts/jev_copy_gate.py verify                  # Judge only unapproved/changed strings
  python3 scripts/jev_copy_gate.py verify --model gemini-decision-2  # Explicit Decision 2 review
  python3 scripts/jev_copy_gate.py check-lock              # Offline hash check (used by scripts/lint.py)
"""
from __future__ import annotations

import argparse
import hashlib
import http.server
import json
import math
import os
import queue
import re
import socketserver
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
KEY_FILE = Path.home() / ".config" / "hackclub-ai" / "api_key"
LOCK_FILE = ROOT / "scripts" / "jev-approved-copy.json"
DASHBOARD_TEMPLATE = ROOT / "scripts" / "jev_dashboard.html"
DEFAULT_OUT_DIR = ROOT / "work" / "jev-audit"

JEV_BASE = "https://ai.hackclub.com/proxy/v1/jev"
JEV_ENDPOINT = f"{JEV_BASE}/systemone"
JEV_MODELS_ENDPOINT = f"{JEV_BASE}/models"

CATALOGS = (
    "FoLog/Resources/Localizable.xcstrings",
    "FoLog/Resources/InfoPlist.xcstrings",
    "FoLog/Resources/AppShortcuts.xcstrings",
)
WEB_I18N = "web/auth/i18n.js"

# Explicit decision thresholds (evaluated on Jev calibrated probabilities & scores)
YOUTH_FIT_THRESHOLD = 0.65
YOUTH_SCORE_THRESHOLD = 2.20

FORMAT_STRIP_RE = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|u|f|@|%)|\$\{[A-Za-z0-9_]+\}|[\s·・,、.。/()\-+0-9:×—–…]")

APP_CONTEXT = (
    "FoLog is a social study-timelapse iOS app for middle and high school students (ages 13-19), "
    "with a crisp, approachable, modern consumer tone similar to BeReal, Instagram, and Setlog. "
    "Good copy is short, natural, everyday, and teen-friendly — NOT stiff, bureaucratic, "
    "enterprise/corporate, robotic translationese, technical jargon, preachy, or cringey forced slang."
)

QUESTIONS = {
    "ja_youth_fit": {
        "type": "noul",
        "instructions": (
            "Considering `category` and `app`, does `japanese` read as natural, crisp, approachable "
            "Japanese that middle and high school students feel comfortable seeing in a modern consumer app? "
            "Short UI labels should be clean and everyday; privacy, permission, error, and support copy "
            "should be plain and friendly rather than stiff legalese or robotic translation."
        ),
        "criteria": {
            "true": "Natural, crisp, approachable everyday Japanese suited to teens in a modern app.",
            "false": "Stiff, overly formal/bureaucratic, technical jargon, wordy, preachy, awkwardly translated, or forced slang.",
        },
    },
    "ja_youth_score": {
        "type": "score",
        "instructions": (
            "Rate how well `japanese` fits FoLog's teen-oriented, crisp, approachable voice "
            "for its `category`."
        ),
        "criteria": [
            "0: Very stiff, bureaucratic, jargon-heavy, robotic translation, or unfriendly for teens.",
            "1: Noticeably formal, wordy, lecturing, or clunky for a teen consumer app.",
            "2: Functional and understandable, but slightly dry, stiff, or generic.",
            "3: Natural, clear, and approachable phrasing suitable for middle and high school students.",
            "4: Effortlessly crisp, modern, and teen-friendly — feels native to BeReal/Instagram/Setlog.",
        ],
    },
    "en_youth_fit": {
        "type": "noul",
        "instructions": (
            "Considering `category` and `app`, does `english` read as natural, crisp, approachable "
            "English that teens feel comfortable seeing in a modern consumer app? "
            "Short UI labels should be clean and everyday; privacy, permission, error, and support copy "
            "should be plain and human rather than stiff enterprise legalese or robotic phrasing."
        ),
        "criteria": {
            "true": "Natural, crisp, approachable everyday English suited to teens in a modern app.",
            "false": "Stiff, overly formal/corporate, technical jargon, wordy, preachy, robotic, or forced slang.",
        },
    },
    "en_youth_score": {
        "type": "score",
        "instructions": (
            "Rate how well `english` fits FoLog's teen-oriented, crisp, approachable voice "
            "for its `category`."
        ),
        "criteria": [
            "0: Very stiff, corporate, jargon-heavy, or robotic phrasing.",
            "1: Noticeably formal, verbose, lecturing, or clunky for a teen consumer app.",
            "2: Functional and clear, but slightly dry, stiff, or generic.",
            "3: Natural, friendly, and concise phrasing suitable for teens.",
            "4: Effortlessly crisp, modern, and teen-friendly — feels native to BeReal/Instagram.",
        ],
    },
    "ja_issue": {
        "type": "choice",
        "instructions": "What is the single biggest tone problem in `japanese`, if any?",
        "criteria": {
            "none": "No tone problem; natural and appropriate for teens.",
            "too_stiff": "Overly formal, bureaucratic, corporate, or polite-heavy.",
            "too_technical": "Uses technical jargon or system-internal wording.",
            "too_wordy": "Too long, explanatory, or cluttered for a mobile UI.",
            "awkward_or_robotic": "Sounds mechanically translated or unnatural in Japanese.",
            "preachy_or_cringe": "Sounds lecturing, nagging, or forced slang.",
        },
    },
    "en_issue": {
        "type": "choice",
        "instructions": "What is the single biggest tone problem in `english`, if any?",
        "criteria": {
            "none": "No tone problem; natural and appropriate for teens.",
            "too_stiff": "Overly formal, corporate, or bureaucratic.",
            "too_technical": "Uses technical jargon or system-internal wording.",
            "too_wordy": "Too long, explanatory, or cluttered for a mobile UI.",
            "awkward_or_robotic": "Reads unnaturally or mechanically.",
            "preachy_or_cringe": "Sounds lecturing, nagging, or forced slang.",
        },
    },
}


def load_api_key() -> str:
    env_key = os.environ.get("HACKCLUB_AI_API_KEY", "").strip()
    if env_key:
        return env_key
    if KEY_FILE.exists():
        val = KEY_FILE.read_text(encoding="utf-8").strip()
        if val:
            return val
    raise RuntimeError(
        f"Hack Club AI API key not found. Set HACKCLUB_AI_API_KEY or save it to {KEY_FILE} (chmod 600)."
    )


def entry_hash(catalog: str, key: str, en: str, ja: str) -> str:
    payload = json.dumps([catalog, key, en, ja], ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:24]


def classify_entry(catalog: str, key: str, en: str, ja: str) -> str:
    if catalog == WEB_I18N:
        return "web_auth"
    if catalog.endswith("InfoPlist.xcstrings"):
        return "privacy_or_permission"
    if catalog.endswith("AppShortcuts.xcstrings"):
        return "shortcut"
    if key.startswith("privacy."):
        return "privacy_or_permission"
    if key.startswith("support."):
        return "support_faq"
    stripped_ja = FORMAT_STRIP_RE.sub("", ja)
    stripped_en = FORMAT_STRIP_RE.sub("", en)
    if len(stripped_ja) == 0 and len(stripped_en) == 0:
        return "format_only"
    if key.endswith(" unit"):
        return "unit_suffix"
    if len(ja) <= 14 and "。" not in ja and "\n" not in ja:
        return "short_ui"
    return "sentence_ui"


def _extract_lang_value(entry: dict[str, Any], lang: str) -> str:
    loc = entry.get("localizations", {}).get(lang, {})
    if "stringUnit" in loc:
        return loc["stringUnit"].get("value", "")
    plural = loc.get("variations", {}).get("plural", {})
    if plural:
        # Join distinct plural forms for full evaluation
        parts = [f"{form}: {item['stringUnit']['value']}" for form, item in sorted(plural.items()) if "stringUnit" in item]
        return " / ".join(parts)
    return ""


def load_all_strings() -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    for rel in CATALOGS:
        path = ROOT / rel
        if not path.exists():
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        for key, entry in sorted(data.get("strings", {}).items()):
            en = _extract_lang_value(entry, "en")
            ja = _extract_lang_value(entry, "ja")
            cat = classify_entry(rel, key, en, ja)
            items.append({
                "id": f"{rel}::{key}",
                "catalog": rel,
                "key": key,
                "en": en,
                "ja": ja,
                "category": cat,
                "exempt": cat in ("format_only", "unit_suffix"),
                "hash": entry_hash(rel, key, en, ja),
            })

    for rel in ("web/landing/privacy/index.html", "web/landing/index.html"):
        def policy_copy(path: Path) -> dict[str, str]:
            return dict(re.findall(r'data-jev="([^"]+)">([^<]+)<', path.read_text(encoding="utf-8")))

        english = policy_copy(ROOT / rel)
        japanese = policy_copy(ROOT / rel.replace("landing/", "landing/ja/"))
        if english.keys() != japanese.keys() or not english:
            raise ValueError("Missing privacy translations")
        for key, en in english.items():
            ja = japanese[key]
            items.append({
                "id": f"{rel}::{key}", "catalog": rel, "key": key, "en": en, "ja": ja,
                "category": classify_entry(rel, key, en, ja), "exempt": False,
                "hash": entry_hash(rel, key, en, ja),
            })

    web_path = ROOT / WEB_I18N
    if web_path.exists():
        res = subprocess.run(
            [
                "node", "--input-type=module", "-e",
                """
                import { translations } from './web/auth/i18n.js';
                const flatten = (o, p = '') => Object.entries(o).reduce((a, [k, v]) => {
                  const key = p ? `${p}.${k}` : k;
                  return (v && typeof v === 'object') ? Object.assign(a, flatten(v, key)) : (a[key] = v, a);
                }, {});
                console.log(JSON.stringify({ en: flatten(translations.en), ja: flatten(translations.ja) }));
                """,
            ],
            cwd=str(ROOT), capture_output=True, text=True, check=True,
        )
        payload = json.loads(res.stdout)
        for key in sorted(set(payload["en"]) | set(payload["ja"])):
            en = str(payload["en"].get(key, ""))
            ja = str(payload["ja"].get(key, ""))
            cat = classify_entry(WEB_I18N, key, en, ja)
            items.append({
                "id": f"{WEB_I18N}::{key}",
                "catalog": WEB_I18N,
                "key": key,
                "en": en,
                "ja": ja,
                "category": cat,
                "exempt": (en.strip() == "" and ja.strip() == "") or cat == "format_only",
                "hash": entry_hash(WEB_I18N, key, en, ja),
            })
    return items


DECISION_MODEL = "gemini-decision-2"
JEV_HTTP_ERRORS = {
    401: "API key rejected",
    402: "daily spending limit reached; resets at 00:00 UTC",
    403: "access forbidden",
    404: "endpoint or model not found",
    429: "rate limit reached",
}


class JudgmentUnavailable(RuntimeError):
    pass


def request_failure(exc: Exception) -> str:
    status = getattr(getattr(exc, "response", None), "status_code", None)
    return f"HTTP {status}" if status is not None else type(exc).__name__


def approval_matches(record, item):
    return bool(record and record.get("hash") == item["hash"]
                and record.get("model") in {"jev-1.16.0", DECISION_MODEL})


def validate_judgment_payload(
    result: Any,
    *,
    require_answer_type: bool,
    token_key: str,
    source: str,
    default_model: str,
) -> dict[str, Any]:
    if not isinstance(result, dict):
        raise ValueError(f"Invalid {source} response")
    answers = result.get("answers")
    if not isinstance(answers, dict):
        raise ValueError(f"Missing {source} answers")
    for name, question in QUESTIONS.items():
        kind = question["type"]
        answer = answers.get(name)
        if not isinstance(answer, dict):
            raise ValueError(f"Invalid {source} answer")
        if require_answer_type:
            if answer.get("type") != kind:
                raise ValueError("Unexpected Decision answer type")
        elif "type" in answer and answer["type"] != kind:
            raise ValueError(f"Unexpected {source} answer type")
        if kind not in answer:
            raise ValueError(f"Missing {source} answer value")
        value = answer[kind]
        if kind == "choice":
            if not isinstance(value, str) or value not in question["criteria"]:
                raise ValueError(f"Invalid {source} issue")
        else:
            upper = 1 if kind == "noul" else 4
            if type(value) not in (float, int) or not (0 <= value <= upper) or not math.isfinite(value):
                raise ValueError(f"Invalid {source} rating")
    usage = result.get("usage")
    if usage is None:
        input_tokens = 0
    elif not isinstance(usage, dict):
        raise ValueError(f"Invalid {source} usage")
    elif token_key not in usage:
        input_tokens = 0
    else:
        raw_tokens = usage[token_key]
        if type(raw_tokens) is not int or raw_tokens < 0:
            raise ValueError(f"Invalid {source} token count")
        input_tokens = raw_tokens
    raw_model = result.get("model")
    resolved_model = raw_model if isinstance(raw_model, str) and raw_model else default_model
    return {
        "model": resolved_model,
        "answers": answers,
        "usage": {"input_tokens": input_tokens},
    }


def gemini_judgment(session, state):
    key = os.getenv("GEMINI_API_KEY") or os.getenv("GOOGLE_API_KEY")
    path = Path.home() / ".config/gemini/api_key"
    if not key and path.is_file():
        key = path.read_text().strip()
    if not key:
        raise JudgmentUnavailable("Missing API key. Set GEMINI_API_KEY or ~/.config/gemini/api_key")
    questions = {}
    for name, question in QUESTIONS.items():
        if question["type"] == "noul":
            criteria = {k + "_description": v for k, v in question["criteria"].items()}
            questions[name] = {**question, "criteria": criteria}
        else:
            questions[name] = question
    response = session.post(
        "https://generativelanguage.googleapis.com/v1beta/decisions",
        headers={"x-goog-api-key": key},
        json={"model": DECISION_MODEL, "input": json.dumps(state, ensure_ascii=False), "questions": questions},
        timeout=60, allow_redirects=False)
    response.raise_for_status()
    parsed = validate_judgment_payload(
        response.json(),
        require_answer_type=True,
        token_key="total_input_tokens",
        source="Gemini",
        default_model=DECISION_MODEL,
    )
    parsed["model"] = DECISION_MODEL
    return parsed


def judge_entry(
    session: Any,
    api_key: str,
    item: dict[str, Any],
    model: str = "jev-1.16.0",
    max_retries: int = 4,
) -> dict[str, Any]:
    if item["exempt"]:
        return {
            **item,
            "model": model,
            "ja_youth_fit": 1.0,
            "ja_youth_score": 4.0,
            "en_youth_fit": 1.0,
            "en_youth_score": 4.0,
            "ja_issue": "none",
            "en_issue": "none",
            "ja_pass": True,
            "en_pass": True,
            "approved": True,
            "latency_ms": 0,
            "usage_input_tokens": 0,
        }

    body = {
        "model": model,
        "state": {
            "app": APP_CONTEXT,
            "catalog": item["catalog"],
            "category": item["category"],
            "key": item["key"],
            "japanese": item["ja"],
            "english": item["en"],
        },
        "questions": QUESTIONS,
    }
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }

    t0 = time.perf_counter()
    data = None
    jev_error = "" if model == DECISION_MODEL else "API key unavailable"
    for attempt in range(max_retries if api_key and model != DECISION_MODEL else 0):
        try:
            resp = session.post(JEV_ENDPOINT, headers=headers, json=body, timeout=30)
            status = resp.status_code
            if status in JEV_HTTP_ERRORS:
                jev_error = f"HTTP {status}: {JEV_HTTP_ERRORS[status]}"
            if status == 429:
                retry_after = resp.headers.get("Retry-After", "")
                if retry_after.isascii() and retry_after.isdecimal() and len(retry_after) <= 10:
                    seconds = int(retry_after)
                    jev_error += f" (Retry-After: {seconds}s)"
                    if attempt + 1 < max_retries and seconds <= 10:
                        time.sleep(seconds)
                        continue
                break
            if status in JEV_HTTP_ERRORS:
                break
            resp.raise_for_status()
            data = validate_judgment_payload(
                resp.json(),
                require_answer_type=False,
                token_key="input_tokens",
                source="Jev",
                default_model=model,
            )
            jev_error = ""
            break
        except (OSError, ValueError) as exc:
            jev_error = request_failure(exc)
            if attempt + 1 < max_retries:
                time.sleep(attempt + 1)
    if data is None:
        try:
            data = gemini_judgment(session, body["state"])
        except (OSError, ValueError, KeyError, TypeError, JudgmentUnavailable) as exc:
            reason = str(exc) if isinstance(exc, JudgmentUnavailable) else request_failure(exc)
            prefix = f"Jev: {jev_error}. " if jev_error else ""
            raise JudgmentUnavailable(f"{prefix}Gemini Decision 2: {reason}") from None
    latency_ms = int((time.perf_counter() - t0) * 1000)
    ans = data["answers"]
    ja_fit = float(ans["ja_youth_fit"]["noul"])
    ja_score = float(ans["ja_youth_score"]["score"])
    en_fit = float(ans["en_youth_fit"]["noul"])
    en_score = float(ans["en_youth_score"]["score"])
    ja_issue = str(ans["ja_issue"]["choice"])
    en_issue = str(ans["en_issue"]["choice"])
    ja_pass = True if not item["ja"].strip() else ((ja_fit >= YOUTH_FIT_THRESHOLD) and (ja_score >= YOUTH_SCORE_THRESHOLD))
    en_pass = True if not item["en"].strip() else ((en_fit >= YOUTH_FIT_THRESHOLD) and (en_score >= YOUTH_SCORE_THRESHOLD))
    return {
        **item,
        "model": data.get("model", model),
        "ja_youth_fit": round(ja_fit, 4),
        "ja_youth_score": round(ja_score, 3),
        "en_youth_fit": round(en_fit, 4),
        "en_youth_score": round(en_score, 3),
        "ja_issue": ja_issue,
        "en_issue": en_issue,
        "ja_pass": ja_pass,
        "en_pass": en_pass,
        "approved": ja_pass and en_pass,
        "latency_ms": latency_ms,
        "usage_input_tokens": data["usage"]["input_tokens"],
        **({"jev_unavailable": jev_error} if jev_error else {}),
    }



class LiveBroadcaster:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._clients: list[queue.Queue[str]] = []
        self._backlog: list[str] = []

    def emit(self, event: str, payload: dict[str, Any]) -> None:
        msg = f"event: {event}\ndata: {json.dumps(payload, ensure_ascii=False)}\n\n"
        with self._lock:
            self._backlog.append(msg)
            for q in list(self._clients):
                q.put(msg)

    def subscribe(self) -> queue.Queue[str]:
        q: queue.Queue[str] = queue.Queue()
        with self._lock:
            for msg in self._backlog:
                q.put(msg)
            self._clients.append(q)
        return q

    def unsubscribe(self, q: queue.Queue[str]) -> None:
        with self._lock:
            if q in self._clients:
                self._clients.remove(q)


def start_dashboard_server(broadcaster: LiveBroadcaster, port: int = 0) -> tuple[socketserver.ThreadingTCPServer, int]:
    html_bytes = DASHBOARD_TEMPLATE.read_bytes()

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args: Any) -> None:  # noqa: D401
            return

        def do_GET(self) -> None:
            if self.path == "/" or self.path.startswith("/?"):
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(html_bytes)))
                self.end_headers()
                self.wfile.write(html_bytes)
                return
            if self.path == "/events":
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                self.send_header("Cache-Control", "no-cache")
                self.send_header("Connection", "keep-alive")
                self.end_headers()
                q = broadcaster.subscribe()
                try:
                    while True:
                        msg = q.get(timeout=30)
                        self.wfile.write(msg.encode("utf-8"))
                        self.wfile.flush()
                except Exception:  # noqa: BLE001
                    pass
                finally:
                    broadcaster.unsubscribe(q)
                return
            self.send_error(404)

    class ReusableTCPServer(socketserver.ThreadingTCPServer):
        allow_reuse_address = True
        daemon_threads = True

    server = ReusableTCPServer(("127.0.0.1", port), Handler)
    actual_port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, actual_port


def export_static_dashboard(report: dict[str, Any], out_html: Path) -> None:
    template = DASHBOARD_TEMPLATE.read_text(encoding="utf-8")
    embed = f"<script>window.__INITIAL_REPORT__ = {json.dumps(report, ensure_ascii=False)};</script>\n"
    html = template.replace("</head>", embed + "</head>", 1)
    out_html.parent.mkdir(parents=True, exist_ok=True)
    out_html.write_text(html, encoding="utf-8")


def load_lock() -> dict[str, Any]:
    if not LOCK_FILE.exists():
        return {"model": "", "thresholds": {"youth_fit": YOUTH_FIT_THRESHOLD, "youth_score": YOUTH_SCORE_THRESHOLD}, "approved": {}}
    return json.loads(LOCK_FILE.read_text(encoding="utf-8"))


def save_lock(results: list[dict[str, Any]], model: str) -> None:
    lock = load_lock()
    approved_map = lock.get("approved", {})
    current_ids = {r["id"] for r in results}
    # Prune deleted keys only when running full set
    for r in results:
        if r.get("approved"):
            approved_map[r["id"]] = {
                "hash": r["hash"],
                "ja_youth_fit": r["ja_youth_fit"],
                "ja_youth_score": r["ja_youth_score"],
                "en_youth_fit": r["en_youth_fit"],
                "en_youth_score": r["en_youth_score"],
                "model": r.get("model", model),
                "exempt": bool(r.get("exempt")),
            }
        elif r["id"] in approved_map and approved_map[r["id"]].get("hash") == r["hash"]:
            del approved_map[r["id"]]
    # Keep sorted keys
    out = {
        "model": model,
        "thresholds": {"youth_fit": YOUTH_FIT_THRESHOLD, "youth_score": YOUTH_SCORE_THRESHOLD},
        "approved": dict(sorted(approved_map.items())),
    }
    LOCK_FILE.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def cmd_models(_args: argparse.Namespace) -> int:
    import requests
    api_key = load_api_key()
    resp = requests.get(JEV_MODELS_ENDPOINT, headers={"Authorization": f"Bearer {api_key}"}, timeout=20)
    resp.raise_for_status()
    print(json.dumps(resp.json(), ensure_ascii=False, indent=2))
    return 0


def cmd_check_lock(_args: argparse.Namespace) -> int:
    if not LOCK_FILE.exists():
        print(f"jev-gate: missing {LOCK_FILE.relative_to(ROOT)}; run python3 scripts/jev_copy_gate.py verify")
        return 1
    lock = load_lock()
    approved_map = lock.get("approved", {})
    items = load_all_strings()
    unapproved = []
    for it in items:
        if it["exempt"]:
            continue
        rec = approved_map.get(it["id"])
        if not approval_matches(rec, it):
            unapproved.append(it)
    if unapproved:
        print(f"jev-gate: {len(unapproved)} unapproved or modified string(s) require Jev approval:")
        for it in unapproved[:20]:
            print(f"  - [{it['catalog']}] {it['key']!r} (ja={it['ja']!r} | en={it['en']!r})")
        if len(unapproved) > 20:
            print(f"  ... and {len(unapproved) - 20} more")
        print("Run: python3 scripts/jev_copy_gate.py verify")
        return 1
    print(f"jev-gate: ok ({len(items)} strings verified against {lock.get('model', 'jev')})")
    return 0


def run_evaluation(
    items: list[dict[str, Any]],
    model: str,
    workers: int,
    broadcaster: LiveBroadcaster | None = None,
    round_label: str = "Round 1",
    prior_by_id: dict[str, dict[str, Any]] | None = None,
) -> tuple[list[dict[str, Any]], str]:
    try:
        api_key = load_api_key()
    except (RuntimeError, OSError):
        api_key = ""
    results: list[dict[str, Any]] = []
    reported_jev_errors: set[str] = set()
    resolved_model = model
    if broadcaster:
        broadcaster.emit("init", {"total": len(items), "model": model, "round": round_label})

    import requests
    session = requests.Session()
    adapter = requests.adapters.HTTPAdapter(pool_connections=workers + 4, pool_maxsize=workers + 4)
    session.mount("https://", adapter)

    with ThreadPoolExecutor(max_workers=workers) as ex:
        futs = {ex.submit(judge_entry, session, api_key, it, model): it for it in items}
        for idx, fut in enumerate(as_completed(futs), 1):
            try:
                res = fut.result()
            except Exception as exc:
                if round_label != "Verify":
                    raise
                reason = str(exc) if isinstance(exc, JudgmentUnavailable) else request_failure(exc)
                print(f"Unavailable: {futs[fut]['id']} ({reason})", file=sys.stderr, flush=True)
                continue
            jev_error = res.get("jev_unavailable")
            if jev_error and jev_error not in reported_jev_errors:
                print(f"Jev unavailable ({jev_error}). Used Gemini Decision 2.", file=sys.stderr, flush=True)
                reported_jev_errors.add(jev_error)
            if res.get("model") and res["model"] != model:
                resolved_model = res["model"]
            if prior_by_id and res["id"] in prior_by_id:
                prev = prior_by_id[res["id"]]
                if prev["ja"] != res["ja"] or prev["en"] != res["en"]:
                    res["rewritten"] = True
                    res["ja_before"] = prev["ja"]
                    res["en_before"] = prev["en"]
                    res["ja_youth_fit_before"] = prev.get("ja_youth_fit")
                    res["en_youth_fit_before"] = prev.get("en_youth_fit")
            results.append(res)
            if broadcaster:
                broadcaster.emit("item", res)
            if idx % 50 == 0 or idx == len(items):
                passed = sum(1 for r in results if r["approved"])
                print(f"[{round_label}] {len(results)}/{len(items)} judged ({passed} passed)", file=sys.stderr, flush=True)

    # Restore deterministic order
    order = {it["id"]: i for i, it in enumerate(items)}
    results.sort(key=lambda r: order.get(r["id"], 0))
    if broadcaster:
        broadcaster.emit("complete", {"total": len(results), "model": resolved_model, "round": round_label})
    return results, resolved_model


def cmd_audit(args: argparse.Namespace) -> int:
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    items = load_all_strings()
    if args.limit:
        items = items[: args.limit]

    prior_by_id: dict[str, dict[str, Any]] | None = None
    if args.prior and Path(args.prior).exists():
        prior_data = json.loads(Path(args.prior).read_text(encoding="utf-8"))
        prior_by_id = {r["id"]: r for r in prior_data.get("items", [])}

    broadcaster = LiveBroadcaster() if args.serve else None
    server = None
    if broadcaster:
        server, port = start_dashboard_server(broadcaster, port=args.port)
        print(f"DASHBOARD_URL=http://127.0.0.1:{port}/", flush=True)
        if args.wait_before_start > 0:
            time.sleep(args.wait_before_start)

    results, resolved_model = run_evaluation(
        items,
        model=args.model,
        workers=args.workers,
        broadcaster=broadcaster,
        round_label=args.round_label,
        prior_by_id=prior_by_id,
    )

    report = {
        "model": resolved_model,
        "round": args.round_label,
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "thresholds": {"youth_fit": YOUTH_FIT_THRESHOLD, "youth_score": YOUTH_SCORE_THRESHOLD},
        "items": results,
    }
    json_path = out_dir / args.json_name
    html_path = out_dir / args.html_name
    json_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    export_static_dashboard(report, html_path)

    if args.update_lock:
        save_lock(results, resolved_model)

    evals = [r for r in results if not r["exempt"]]
    passed = [r for r in evals if r["approved"]]
    failed = [r for r in evals if not r["approved"]]
    print(
        f"Summary ({resolved_model}): {len(passed)}/{len(evals)} approved "
        f"({(len(passed)/max(1,len(evals)))*100:.1f}%), {len(failed)} failed. "
        f"Report: {json_path} | Dashboard: {html_path}",
        flush=True,
    )

    if server and args.hold_after > 0:
        time.sleep(args.hold_after)
        server.shutdown()
    return 1 if (args.strict and failed) else 0


def cmd_verify(args: argparse.Namespace) -> int:
    lock = load_lock()
    approved_map = lock.get("approved", {})
    items = load_all_strings()
    pending = [
        it for it in items
        if not it["exempt"] and not approval_matches(approved_map.get(it["id"]), it)
    ]
    if not pending:
        print(f"jev-gate: all {len(items)} strings already approved.")
        return 0
    print(f"jev-gate: judging {len(pending)} new/modified string(s) with {args.model}...")
    results, resolved_model = run_evaluation(pending, model=args.model, workers=args.workers, round_label="Verify")
    save_lock(results, resolved_model)
    failed = [r for r in results if not r["approved"]]
    if len(results) != len(pending):
        print(f"Missing {len(pending) - len(results)} judgments. Approval incomplete.")
    if failed:
        print(f"\njev-gate: REJECTED {len(failed)}/{len(results)} string(s):")
        for r in failed:
            print(
                f"  FAIL [{r['catalog']}] {r['key']!r}\n"
                f"    JA ({r['ja_youth_fit']*100:.1f}%, score {r['ja_youth_score']:.2f}, {r['ja_issue']}): {r['ja']!r}\n"
                f"    EN ({r['en_youth_fit']*100:.1f}%, score {r['en_youth_score']:.2f}, {r['en_issue']}): {r['en']!r}"
            )
        return 1
    if len(results) != len(pending):
        return 1
    print(f"jev-gate: APPROVED all {len(results)} new/modified string(s) ({resolved_model}).")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="FoLog Jev Youth-Fit Copy Auditor & Gate")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_models = sub.add_parser("models", help="List available Jev models")
    p_models.set_defaults(func=cmd_models)

    p_lock = sub.add_parser("check-lock", help="Offline verification against jev-approved-copy.json")
    p_lock.set_defaults(func=cmd_check_lock)

    p_verify = sub.add_parser("verify", help="Judge only new/modified strings and update lockfile")
    p_verify.add_argument("--model", default="jev-1.16.0")
    p_verify.add_argument("--workers", type=int, default=12)
    p_verify.set_defaults(func=cmd_verify)

    p_audit = sub.add_parser("audit", help="Run full Jev audit across all FoLog strings")
    p_audit.add_argument("--model", default="jev-1.16.0")
    p_audit.add_argument("--workers", type=int, default=12)
    p_audit.add_argument("--limit", type=int, default=0)
    p_audit.add_argument("--serve", action="store_true")
    p_audit.add_argument("--port", type=int, default=8765)
    p_audit.add_argument("--wait-before-start", type=float, default=2.0)
    p_audit.add_argument("--hold-after", type=float, default=3.0)
    p_audit.add_argument("--out-dir", default=str(DEFAULT_OUT_DIR))
    p_audit.add_argument("--json-name", default="audit.json")
    p_audit.add_argument("--html-name", default="dashboard.html")
    p_audit.add_argument("--round-label", default="Round 1")
    p_audit.add_argument("--prior", default="")
    p_audit.add_argument("--update-lock", action="store_true")
    p_audit.add_argument("--strict", action="store_true")
    p_audit.set_defaults(func=cmd_audit)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
