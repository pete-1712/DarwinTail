#!/usr/bin/env python3
"""Acoustic & Digital Voice-Transfer Loopback Test Runner (Modes C, A, B).

Modes:
  digital          (Mode C): Injects 16 kHz mono PCM16 WAV fixtures as real-time 100 ms
                             0x10 WebSocket frames over Tailscale WSS -> FluidAudioSTT -> TextEdit.
  acoustic-mac     (Mode A): Plays 48 kHz WAV fixtures through Mac speaker (`afplay`) while
                             Android WebView holds PTT via CDP -> Air -> Android Mic -> WSS -> TextEdit.
  acoustic-android (Mode B): Plays 48 kHz WAV fixtures on Android device speaker while
                             Android WebView holds PTT via CDP (supports --aec on|off|both).
  all                      : Runs digital, acoustic-mac, acoustic-android in sequence.

Reports are written under .loop/voice_loopback/report_*.json.
Zero external Python dependencies; reuses test_e2e_features, test_tailscale_wireless, glide_ui_harness.
"""
from __future__ import annotations

import argparse
import array
import json
import math
import pathlib
import re
import subprocess
import sys
import time
import wave
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import glide_ui_harness as ui  # noqa: E402
import test_e2e_features as e2e  # noqa: E402
import test_tailscale_wireless as tsw  # noqa: E402

OUT_DIR = ROOT / ".loop" / "voice_loopback"
MANIFEST_PATH = OUT_DIR / "fixtures" / "manifest.json"
CHUNK_MS = 100
SAMPLES_PER_CHUNK_16K = 1600  # 100 ms @ 16 kHz
BYTES_PER_CHUNK_16K = SAMPLES_PER_CHUNK_16K * 2  # Int16 mono

DOMAIN_ALIASES: list[tuple[str, str]] = [
    ("tail scale", "tailscale"),
    ("web rtc", "webrtc"),
    ("web r t c", "webrtc"),
    ("video toolbox", "videotoolbox"),
    ("video tool box", "videotoolbox"),
    ("para keet", "parakeet"),
    ("paper clips", "paperclips"),
    ("1", "one"),
    ("2", "two"),
    ("3", "three"),
]


# ---------------------------------------------------------------------------
# Deterministic Metrics Module
# ---------------------------------------------------------------------------

def _strip_punct(text: str) -> str:
    # Lowercase, keep alphanumeric, apostrophes inside words, and spaces.
    t = text.lower().replace("’", "'").replace("‘", "'")
    t = re.sub(r"[^a-z0-9'\s]", " ", t)
    t = re.sub(r"\s+", " ", t).strip()
    return t


def normalize_words_strict(text: str) -> list[str]:
    cleaned = _strip_punct(text)
    return cleaned.split() if cleaned else []


def normalize_words(text: str) -> list[str]:
    cleaned = _strip_punct(text)
    if not cleaned:
        return []
    for src, dst in DOMAIN_ALIASES:
        cleaned = re.sub(rf"\b{re.escape(src)}\b", dst, cleaned)
    return cleaned.split()


def _levenshtein(a: list[str] | str, b: list[str] | str) -> int:
    n, m = len(a), len(b)
    if n == 0:
        return m
    if m == 0:
        return n
    prev = list(range(m + 1))
    curr = [0] * (m + 1)
    for i in range(1, n + 1):
        curr[0] = i
        ai = a[i - 1]
        for j in range(1, m + 1):
            cost = 0 if ai == b[j - 1] else 1
            curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
        prev, curr = curr, prev
    return prev[m]


def wer(ref: str, hyp: str, normalized: bool = False) -> float:
    r = normalize_words(ref) if normalized else normalize_words_strict(ref)
    h = normalize_words(hyp) if normalized else normalize_words_strict(hyp)
    if not r:
        return 0.0 if not h else 1.0
    return round(_levenshtein(r, h) / float(len(r)), 4)


def cer(ref: str, hyp: str, normalized: bool = False) -> float:
    r = " ".join(normalize_words(ref)) if normalized else " ".join(normalize_words_strict(ref))
    h = " ".join(normalize_words(hyp)) if normalized else " ".join(normalize_words_strict(hyp))
    if not r:
        return 0.0 if not h else 1.0
    return round(_levenshtein(r, h) / float(len(r)), 4)


def first_word_retained(ref: str, hyp: str, normalized: bool = False) -> bool | None:
    r = normalize_words(ref) if normalized else normalize_words_strict(ref)
    if not r:
        return None
    h = normalize_words(hyp) if normalized else normalize_words_strict(hyp)
    return bool(h) and h[0] == r[0]


def last_word_retained(ref: str, hyp: str, normalized: bool = False) -> bool | None:
    r = normalize_words(ref) if normalized else normalize_words_strict(ref)
    if not r:
        return None
    h = normalize_words(hyp) if normalized else normalize_words_strict(hyp)
    return bool(h) and h[-1] == r[-1]


def compute_metrics(ref: str, hyp: str) -> dict[str, Any]:
    return {
        "werStrict": wer(ref, hyp, normalized=False),
        "cerStrict": cer(ref, hyp, normalized=False),
        "werNorm": wer(ref, hyp, normalized=True),
        "cerNorm": cer(ref, hyp, normalized=True),
        "firstWordRetained": first_word_retained(ref, hyp, normalized=False),
        "lastWordRetained": last_word_retained(ref, hyp, normalized=False),
        "firstWordRetainedNorm": first_word_retained(ref, hyp, normalized=True),
        "lastWordRetainedNorm": last_word_retained(ref, hyp, normalized=True),
    }


def audio_stats_from_pcm16(pcm_bytes: bytes, sample_rate: int = 16000, chunk_ms: int = 100) -> dict[str, Any]:
    samples = array.array("h")
    samples.frombytes(pcm_bytes)
    if sys.byteorder != "little":
        samples.byteswap()
    n = len(samples)
    if n == 0:
        return {"rmsDbfs": -120.0, "peakDbfs": -120.0, "clippedSamples": 0, "zeroChunkRatio": 1.0}
    full = 32767.0
    acc = sum(float(s) * float(s) for s in samples)
    rms_val = math.sqrt(acc / n)
    peak = max(abs(s) for s in samples)
    clipped = sum(1 for s in samples if s >= 32767 or s <= -32768)
    clen = max(1, int(sample_rate * chunk_ms / 1000))
    zchunks = 0
    tchunks = 0
    for i in range(0, n, clen):
        tchunks += 1
        if all(x == 0 for x in samples[i:i + clen]):
            zchunks += 1
    return {
        "rmsDbfs": round(20.0 * math.log10(rms_val / full), 2) if rms_val > 0 else -120.0,
        "peakDbfs": round(20.0 * math.log10(peak / full), 2) if peak > 0 else -120.0,
        "clippedSamples": clipped,
        "zeroChunkRatio": round(zchunks / max(1, tchunks), 4),
    }


def percentile(values: list[float], pct: float) -> float | None:
    if not values:
        return None
    s = sorted(values)
    idx = (len(s) - 1) * (pct / 100.0)
    lo = int(math.floor(idx))
    hi = int(math.ceil(idx))
    if lo == hi:
        return round(s[lo], 1)
    return round(s[lo] + (s[hi] - s[lo]) * (idx - lo), 1)


def read_wav_pcm(path: pathlib.Path) -> tuple[bytes, int, float]:
    with wave.open(str(path), "rb") as wf:
        sr = wf.getframerate()
        assert wf.getnchannels() == 1 and wf.getsampwidth() == 2, f"Invalid WAV format: {path}"
        nframes = wf.getnframes()
        raw = wf.readframes(nframes)
        dur_ms = nframes * 1000.0 / sr
    return raw, sr, dur_ms


# ---------------------------------------------------------------------------
# macOS TextEdit & Safety Helpers
# ---------------------------------------------------------------------------

def get_frontmost_app() -> str:
    try:
        return e2e.osascript(
            'tell application "System Events" to get name of first application process whose frontmost is true'
        )
    except Exception:
        return ""


def open_clean_textedit() -> None:
    e2e.osascript(
        'tell application "TextEdit"\nactivate\nmake new document with properties {text:""}\nend tell'
    )
    time.sleep(0.9)


def clear_textedit() -> None:
    try:
        e2e.osascript('tell application "TextEdit" to set text of front document to ""')
        time.sleep(0.25)
    except Exception:
        pass


def ensure_textedit_front() -> None:
    if get_frontmost_app() != "TextEdit":
        try:
            e2e.osascript('tell application "TextEdit" to activate')
            time.sleep(0.3)
        except Exception:
            pass


def read_textedit_text() -> str:
    try:
        return e2e.osascript('tell application "TextEdit" to get text of front document')
    except Exception:
        return ""


def close_textedit_temp(prev_app: str) -> None:
    try:
        e2e.osascript('tell application "TextEdit" to close front document saving no')
    except Exception:
        pass
    if prev_app and prev_app != "TextEdit":
        try:
            e2e.activate_app(prev_app)
        except Exception:
            pass


# ---------------------------------------------------------------------------
# Fixture Selection
# ---------------------------------------------------------------------------

def load_manifest() -> dict[str, Any]:
    if not MANIFEST_PATH.exists():
        raise FileNotFoundError(
            f"Fixture manifest not found at {MANIFEST_PATH}. Run `python3 scripts/voice_fixtures.py` first."
        )
    return json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))


def select_fixtures(manifest: dict[str, Any], cases_arg: str | None) -> list[dict[str, Any]]:
    fixtures = manifest["fixtures"]
    if not cases_arg:
        return fixtures
    wanted = {tok.strip().lower() for tok in cases_arg.split(",") if tok.strip()}
    selected = [
        f for f in fixtures
        if f["id"].lower() in wanted or f["group"].lower() in wanted
    ]
    if not selected:
        raise ValueError(f"No fixtures matched --cases {cases_arg!r}")
    return selected


def evaluate_case_pass(fixture: dict[str, Any], hyp: str, doc_before: str, doc_after: str, res_msg: dict[str, Any] | None) -> tuple[bool, str]:
    fid = fixture["id"]
    if fid == "V10_silence":
        ok = (hyp or "").strip() == ""
        return ok, "" if ok else f"hallucinated={hyp!r}"
    if fid == "V8_cmd_delete":
        ok = bool(res_msg and res_msg.get("ok") is True) and len(doc_after) < len(doc_before)
        return ok, "" if ok else f"before_len={len(doc_before)} after_len={len(doc_after)} res={res_msg}"
    if fid == "V8_cmd_undo":
        summary = str((res_msg or {}).get("summary", ""))
        ok = bool(res_msg and res_msg.get("ok") is True) and (
            "undid" in summary.lower() or len(doc_after) > len(doc_before)
        )
        return ok, "" if ok else f"summary={summary!r} before_len={len(doc_before)} after_len={len(doc_after)}"
    if fid == "V8_cmd_base":
        ok = bool(hyp.strip()) and len(doc_after) > len(doc_before)
        return ok, "" if ok else f"hyp={hyp!r} after_len={len(doc_after)}"
    m = compute_metrics(fixture["text"], hyp)
    if fid == "V2_plosive":
        ok = bool(m["firstWordRetained"]) and m["werNorm"] <= 0.35
        return ok, "" if ok else f"first={m['firstWordRetained']} werNorm={m['werNorm']}"
    if fid == "V6_noise_8db":
        ok = bool(hyp.strip()) and m["werNorm"] <= 0.65
        return ok, "" if ok else f"werNorm={m['werNorm']}"
    ok = bool(hyp.strip()) and m["werNorm"] <= 0.35
    return ok, "" if ok else f"werNorm={m['werNorm']}"


def summarize_results(cases: list[dict[str, Any]]) -> dict[str, Any]:
    stt_vals = [c["sttMs"] for c in cases if isinstance(c.get("sttMs"), (int, float))]
    e2t_vals = [c["endToTranscriptMs"] for c in cases if isinstance(c.get("endToTranscriptMs"), (int, float))]
    e2type_vals = [c["endToTypedMs"] for c in cases if isinstance(c.get("endToTypedMs"), (int, float))]
    wer_vals = [
        c["metrics"]["werNorm"] for c in cases
        if c.get("metrics") and c["id"] not in ("V10_silence", "V8_cmd_delete", "V8_cmd_undo")
    ]
    return {
        "totalCases": len(cases),
        "passedCases": sum(1 for c in cases if c.get("ok")),
        "failedCases": sum(1 for c in cases if not c.get("ok")),
        "meanWerNorm": round(sum(wer_vals) / len(wer_vals), 4) if wer_vals else None,
        "sttMsP50": percentile(stt_vals, 50),
        "sttMsP95": percentile(stt_vals, 95),
        "endToTranscriptMsP50": percentile(e2t_vals, 50),
        "endToTranscriptMsP95": percentile(e2t_vals, 95),
        "endToTypedMsP50": percentile(e2type_vals, 50),
        "endToTypedMsP95": percentile(e2type_vals, 95),
    }


def print_compact_table(mode_label: str, cases: list[dict[str, Any]], report_path: pathlib.Path) -> None:
    print(f"\n=== {mode_label} ===")
    print("id | WER(s/n) | CER(s/n) | 1st/last | partials | sttMs | endToTranscriptMs | status")
    for c in cases:
        m = c.get("metrics") or {}
        if c["id"] in ("V10_silence", "V8_cmd_delete", "V8_cmd_undo"):
            wer_s = "-"
            cer_s = "-"
            fl_s = "-"
        else:
            wer_s = f"{m.get('werStrict', '-')}/{m.get('werNorm', '-')}"
            cer_s = f"{m.get('cerStrict', '-')}/{m.get('cerNorm', '-')}"
            fl_s = f"{'Y' if m.get('firstWordRetained') else 'N'}/{'Y' if m.get('lastWordRetained') else 'N'}"
        st = "PASS" if c.get("ok") else f"FAIL({c.get('note', '')})"
        stt_disp = "-" if c.get("sttMs") is None else c.get("sttMs")
        e2t_disp = "-" if c.get("endToTranscriptMs") is None else c.get("endToTranscriptMs")
        print(
            f"{c['id']} | {wer_s} | {cer_s} | {fl_s} | "
            f"{c.get('partialsCount', 0)} | {stt_disp} | {e2t_disp} | {st}"
        )
    s = summarize_results(cases)
    print(
        f"Summary: {s['passedCases']}/{s['totalCases']} passed | "
        f"meanWER(norm)={s['meanWerNorm']} | "
        f"stt P50/P95={s['sttMsP50']}/{s['sttMsP95']} ms | "
        f"e2t P50/P95={s['endToTranscriptMsP50']}/{s['endToTranscriptMsP95']} ms -> {report_path}"
    )


# ---------------------------------------------------------------------------
# Mode C: Digital WSS Injection (16 kHz PCM16, 100 ms real-time chunks)
# ---------------------------------------------------------------------------

def _poll_ws_messages(ws: tsw.TLSWSClient, timeout: float = 0.0) -> list[dict[str, Any]]:
    msgs: list[dict[str, Any]] = []
    if timeout <= 0:
        old_to = ws.sock.gettimeout()
        try:
            res = ws.recv_frame(timeout=0.05)
            while res is not None:
                op, payload = res
                if op == 0x1:
                    try:
                        msgs.append(json.loads(payload.decode("utf-8")))
                    except Exception:
                        pass
                res = ws.recv_frame(timeout=0.05)
        except Exception:
            pass
        finally:
            ws.sock.settimeout(old_to)
        return msgs
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        res = ws.recv_frame(timeout=max(0.05, min(0.25, deadline - time.monotonic())))
        if res is None:
            continue
        op, payload = res
        if op == 0x1:
            try:
                msgs.append(json.loads(payload.decode("utf-8")))
            except Exception:
                pass
    return msgs


def _drain_pending_ws(ws: tsw.TLSWSClient, max_s: float = 0.3) -> None:
    deadline = time.monotonic() + max_s
    while time.monotonic() < deadline:
        res = ws.recv_frame(timeout=0.05)
        if res is None:
            break


def run_mode_digital(fixtures: list[dict[str, Any]], host: str, skip_ui: bool) -> dict[str, Any]:
    prev_app = get_frontmost_app()
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    ws: tsw.TLSWSClient | None = None
    doc_opened = False
    cases_out: list[dict[str, Any]] = []
    server_info: dict[str, Any] = {}

    try:
        token = e2e.get_pairing_token()
        ws = tsw.TLSWSClient(host, 443, "/ws", token)
        _, _, hello = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "hello", timeout=6.0)
        if isinstance(hello, dict):
            server_info = {
                "sttModel": hello.get("sttModel"),
                "voiceMode": hello.get("voiceMode"),
                "tier": hello.get("tier"),
            }

        open_clean_textedit()
        doc_opened = True
        ensure_textedit_front()
        ws.send_json({"type": "voice_mode", "mode": "dictate"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)

        prev_group = None
        for fx in fixtures:
            fid = fx["id"]
            grp = fx["group"]

            # Keep TextEdit state across V8_cmd_base -> V8_cmd_delete -> V8_cmd_undo; clear otherwise
            if grp == "V8" and fid != "V8_cmd_base":
                pass
            else:
                clear_textedit()

            # Honor burst gap for V7_burst_2 and V7_burst_3
            if fid in ("V7_burst_2", "V7_burst_3"):
                time.sleep(fx.get("burstGapMs", 1500) / 1000.0)

            ensure_textedit_front()
            doc_before = read_textedit_text()
            _drain_pending_ws(ws, max_s=0.15)

            wav_path = ROOT / fx["wav16k"]
            pcm, sr, dur_ms = read_wav_pcm(wav_path)
            assert sr == 16000
            input_stats = audio_stats_from_pcm16(pcm, sample_rate=16000, chunk_ms=CHUNK_MS)

            partials: list[dict[str, Any]] = []
            t_start = time.monotonic()
            first_partial_ms: float | None = None
            transcript_msg: dict[str, Any] | None = None
            result_msg: dict[str, Any] | None = None

            ws.send_json({"type": "audio_start"})
            # Stream 100 ms chunks at real-time cadence so speculative partials fire naturally.
            chunk_idx = 0
            for off in range(0, len(pcm), BYTES_PER_CHUNK_16K):
                ws.send_binary(b"\x10" + pcm[off:off + BYTES_PER_CHUNK_16K])
                chunk_idx += 1
                next_due = t_start + (chunk_idx * CHUNK_MS / 1000.0)
                while True:
                    rem = next_due - time.monotonic()
                    if rem <= 0:
                        break
                    res = ws.recv_frame(timeout=min(0.04, rem))
                    if res is None:
                        continue
                    op, payload = res
                    if op == 0x1:
                        try:
                            msg = json.loads(payload.decode("utf-8"))
                        except Exception:
                            continue
                        if msg.get("type") == "transcript_partial":
                            elapsed = round((time.monotonic() - t_start) * 1000.0, 1)
                            if first_partial_ms is None:
                                first_partial_ms = elapsed
                            partials.append({
                                "atMs": elapsed,
                                "sttMs": round(float(msg.get("sttMs", 0.0)), 1),
                                "text": msg.get("text", ""),
                            })

            t_end = time.monotonic()
            ws.send_json({"type": "audio_end"})

            end_to_transcript_ms: float | None = None
            deadline = time.monotonic() + 45.0
            while time.monotonic() < deadline:
                if transcript_msg is not None and result_msg is not None:
                    break
                # Server does NOT emit a `result` when transcript is empty (e.g., V10_silence).
                if transcript_msg is not None and not (transcript_msg.get("text") or "").strip():
                    break
                res = ws.recv_frame(timeout=max(0.05, min(0.3, deadline - time.monotonic())))
                if res is None:
                    continue
                op, payload = res
                if op != 0x1:
                    continue
                try:
                    msg = json.loads(payload.decode("utf-8"))
                except Exception:
                    continue
                mtype = msg.get("type")
                if mtype == "transcript_partial":
                    elapsed = round((time.monotonic() - t_start) * 1000.0, 1)
                    if first_partial_ms is None:
                        first_partial_ms = elapsed
                    partials.append({
                        "atMs": elapsed,
                        "sttMs": round(float(msg.get("sttMs", 0.0)), 1),
                        "text": msg.get("text", ""),
                    })
                elif mtype == "transcript":
                    transcript_msg = msg
                    end_to_transcript_ms = round((time.monotonic() - t_end) * 1000.0, 1)
                elif mtype == "result":
                    result_msg = msg
                elif mtype == "error":
                    result_msg = msg
                    break

            # Wait briefly for TextEdit document to reflect the typed/erased/undone edit.
            doc_after = doc_before
            end_to_typed_ms: float | None = None
            if transcript_msg and (transcript_msg.get("text") or "").strip():
                poll_deadline = time.monotonic() + 2.0
                while time.monotonic() < poll_deadline:
                    cur = read_textedit_text()
                    if cur != doc_before:
                        doc_after = cur
                        end_to_typed_ms = round((time.monotonic() - t_end) * 1000.0, 1)
                        break
                    time.sleep(0.08)
                else:
                    doc_after = read_textedit_text()
                    end_to_typed_ms = round((time.monotonic() - t_end) * 1000.0, 1)

            hyp = (transcript_msg or {}).get("text", "")
            stt_ms = round(float((transcript_msg or {}).get("sttMs", 0.0)), 1) if transcript_msg else None
            metrics = compute_metrics(fx["text"], hyp)
            ok, note = evaluate_case_pass(fx, hyp, doc_before, doc_after, result_msg)

            entry = {
                "id": fid,
                "group": grp,
                "mode": "digital",
                "durationMs": round(dur_ms, 1),
                "reference": fx["text"],
                "transcript": hyp,
                "textEditBefore": doc_before,
                "textEditAfter": doc_after,
                "metrics": metrics,
                "audioStats": input_stats,
                "partialsCount": len(partials),
                "timeToFirstPartialMs": first_partial_ms,
                "partials": partials,
                "sttMs": stt_ms,
                "endToTranscriptMs": end_to_transcript_ms,
                "endToTypedMs": end_to_typed_ms,
                "result": result_msg,
                "ok": ok,
                "note": note,
            }
            if "actualSnrDb" in fx:
                entry["snrDb"] = fx["actualSnrDb"]
            cases_out.append(entry)
            prev_group = grp

        ws.send_json({"type": "voice_mode", "mode": "auto"})
        ws.send_json({"type": "mode", "tier": "tiles", "maxWidth": 1280})
    finally:
        if ws is not None:
            ws.close()
        if doc_opened:
            close_textedit_temp(prev_app)
        subprocess.run(["pbcopy"], input=orig_clip, text=True, timeout=5)

    report = {
        "mode": "digital",
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "host": host,
        "server": server_info,
        "skipUi": skip_ui,
        "summary": summarize_results(cases_out),
        "cases": cases_out,
    }
    report_path = OUT_DIR / "report_digital.json"
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print_compact_table("Mode C (Digital WSS 16kHz)", cases_out, report_path)
    return report


# ---------------------------------------------------------------------------
# Shared WebView Telemetry Helpers (Modes A & B)
# ---------------------------------------------------------------------------

def _read_voice_stats(h: ui.GlideUIHarness) -> dict[str, Any] | None:
    try:
        return h.eval_js("window.__glideVoiceStats ? JSON.parse(JSON.stringify(window.__glideVoiceStats)) : null")
    except Exception:
        return None


def _reset_voice_stats(h: ui.GlideUIHarness) -> bool:
    try:
        return bool(h.eval_js("""
        (() => {
          if (typeof window.__glideResetVoiceStats === 'function') {
            window.__glideResetVoiceStats();
            return true;
          }
          if (window.__glideVoiceStats && typeof window.__glideVoiceStats === 'object') {
            window.__glideVoiceStats = {};
            return true;
          }
          return false;
        })()
        """))
    except Exception:
        return False


def _set_audio_constraints(h: ui.GlideUIHarness, aec: bool) -> dict[str, Any]:
    try:
        res = h.eval_js(f"""
        (() => {{
          if (typeof window.__glideSetAudioConstraints === 'function') {{
            window.__glideSetAudioConstraints({{ echoCancellation: {str(aec).lower()} }});
            return {{ supported: true, echoCancellation: {str(aec).lower()} }};
          }}
          return {{ supported: false, note: '__glideSetAudioConstraints not installed yet' }};
        }})()
        """)
        return res if isinstance(res, dict) else {"supported": False}
    except Exception as exc:
        return {"supported": False, "note": str(exc)}


def _extract_stt_ms_from_badge(badge: str) -> float | None:
    m = re.search(r"(\d+(?:\.\d+)?)\s*ms", badge or "")
    return float(m.group(1)) if m else None


def _clean_toast_transcript(toast_main: str) -> str:
    t = (toast_main or "").strip()
    if t.startswith("“") and t.endswith("”"):
        t = t[1:-1]
    elif t.startswith('"') and t.endswith('"'):
        t = t[1:-1]
    return t.strip()


_STALE_TOAST_STRINGS = frozenset({
    "listening…",
    "listening...",
    "transcribing…",
    "transcribing...",
    "stopped.",
    "stopped",
})


def _extract_transcript_and_timings(
    vstats: dict[str, Any] | None,
    toast_main: str,
    toast_badge: str,
    fallback_e2t_ms: float | None = None,
) -> tuple[str, float | None, float | None]:
    """Extract (transcript, stt_ms, end_to_transcript_ms) preferring voiceStatsRaw.

    Falls back to toastMain only when voiceStatsRaw is unsupported (None) AND
    toastBadge starts with "STT ", preventing stale toast strings ("Listening…",
    "Transcribing…", "Stopped.") from leaking into transcripts.
    """
    tb = (toast_badge or "").strip()
    tb_is_stt = tb.upper().startswith("STT ")

    if isinstance(vstats, dict):
        raw_tr = vstats.get("lastTranscript")
        hyp = raw_tr.strip() if isinstance(raw_tr, str) else ""

        stt_raw = vstats.get("lastSttMs")
        if stt_raw is None:
            stt_raw = vstats.get("sttMs")
        if isinstance(stt_raw, (int, float)) and not isinstance(stt_raw, bool):
            stt_ms: float | None = round(stt_raw, 1)
        else:
            stt_ms = _extract_stt_ms_from_badge(tb) if tb_is_stt else None

        e2t_raw = vstats.get("endToTranscriptMs")
        if isinstance(e2t_raw, (int, float)) and not isinstance(e2t_raw, bool):
            e2t_ms: float | None = round(e2t_raw, 1)
        else:
            e2t_ms = fallback_e2t_ms
        return hyp, stt_ms, e2t_ms

    cleaned_toast = _clean_toast_transcript(toast_main)
    if tb_is_stt and cleaned_toast.lower() not in _STALE_TOAST_STRINGS:
        hyp = cleaned_toast
        stt_ms = _extract_stt_ms_from_badge(tb)
    else:
        hyp = ""
        stt_ms = None
    return hyp, stt_ms, fallback_e2t_ms


def _run_acoustic_case(
    h: ui.GlideUIHarness,
    fx: dict[str, Any],
    mode: str,
    play_fn,
    aec_label: str | None = None,
) -> dict[str, Any]:
    fid = fx["id"]
    grp = fx["group"]

    if grp == "V8" and fid != "V8_cmd_base":
        pass
    else:
        clear_textedit()

    if fid in ("V7_burst_2", "V7_burst_3"):
        time.sleep(fx.get("burstGapMs", 1500) / 1000.0)

    ensure_textedit_front()
    doc_before = read_textedit_text()
    has_reset = _reset_voice_stats(h)
    pre_stats = _read_voice_stats(h)
    pre_ptt_result_at = pre_stats.get("lastResultAt") if isinstance(pre_stats, dict) else None
    pre_ptt_transcript = pre_stats.get("lastTranscript") if isinstance(pre_stats, dict) else None

    st_before = h.state()
    ui_healthy = st_before.get("connDot") == "ok" and not st_before.get("reconnecting")

    # Hold PTT, wait 250 ms for mic/pre-roll engage
    h.ptt(True)
    time.sleep(0.25)

    saw_recording = False
    partials_seen: list[str] = []

    def poll_during_play() -> None:
        nonlocal saw_recording
        try:
            st = h.state()
            if st.get("pttRecording") or st.get("pttArmed"):
                saw_recording = True
            tm = (st.get("toastMain") or "").strip()
            badge = (st.get("toastBadge") or "").strip().lower()
            if tm and ("live" in badge or "partial" in badge) and tm not in partials_seen:
                partials_seen.append(tm)
        except Exception:
            pass

    play_meta = play_fn(fx, poll_during_play)

    # Trailing 250 ms tail before releasing PTT
    time.sleep(0.25)
    poll_during_play()
    t_end = time.monotonic()
    h.ptt(False)

    # Poll for voiceStatsRaw completion, TextEdit change, or legacy STT toast fallback
    max_wait = 5.0 if fid == "V10_silence" else 18.0
    deadline = time.monotonic() + max_wait
    doc_after = doc_before
    end_to_typed_ms: float | None = None
    toast_main = ""
    toast_badge = ""
    fallback_e2t_ms: float | None = None
    last_stt_seen = False
    vstats: dict[str, Any] | None = None
    vstats_done_at: float | None = None
    silence_fast_path = False

    while time.monotonic() < deadline:
        st = h.state()
        tm = (st.get("toastMain") or "").strip()
        tb = (st.get("toastBadge") or "").strip()
        if tb.upper().startswith("STT ") and not last_stt_seen:
            toast_main = tm
            toast_badge = tb
            fallback_e2t_ms = round((time.monotonic() - t_end) * 1000.0, 1)
            last_stt_seen = True
        elif tm and not toast_main:
            toast_main = tm
            toast_badge = tb

        cur_vstats = _read_voice_stats(h)
        if cur_vstats is not None:
            vstats = cur_vstats
        if isinstance(cur_vstats, dict):
            cur_result_at = cur_vstats.get("lastResultAt")
            cur_transcript = cur_vstats.get("lastTranscript")
            cur_e2t = cur_vstats.get("endToTranscriptMs")
            cur_stt_ms = cur_vstats.get("lastSttMs")
            e2t_set = isinstance(cur_e2t, (int, float)) and not isinstance(cur_e2t, bool)
            result_updated = (
                isinstance(cur_result_at, (int, float))
                and not isinstance(cur_result_at, bool)
                and cur_result_at > 0
                and cur_result_at != pre_ptt_result_at
            )
            transcript_updated = (
                isinstance(cur_transcript, str)
                and cur_transcript.strip() != ""
                and cur_transcript != pre_ptt_transcript
                and e2t_set
            )
            is_silence_done = (
                isinstance(cur_stt_ms, (int, float))
                and not isinstance(cur_stt_ms, bool)
                and cur_stt_ms == 0
                and e2t_set
            )
            if is_silence_done:
                silence_fast_path = True
            if result_updated or transcript_updated or is_silence_done:
                if vstats_done_at is None:
                    vstats_done_at = time.monotonic()

        cur_doc = read_textedit_text()
        if cur_doc != doc_before and end_to_typed_ms is None:
            doc_after = cur_doc
            end_to_typed_ms = round((time.monotonic() - t_end) * 1000.0, 1)

        if silence_fast_path or (fid == "V10_silence" and (vstats_done_at is not None or last_stt_seen)):
            break
        if vstats_done_at is not None and (end_to_typed_ms is not None or (time.monotonic() - vstats_done_at) >= 1.0):
            break
        if not isinstance(cur_vstats, dict) and last_stt_seen and end_to_typed_ms is not None:
            break
        time.sleep(0.15)

    doc_after = read_textedit_text()
    final_vstats = _read_voice_stats(h)
    if final_vstats is not None:
        vstats = final_vstats
    vstats_dict = vstats if isinstance(vstats, dict) else {}

    hyp, stt_ms, end_to_transcript_ms = _extract_transcript_and_timings(
        vstats=vstats,
        toast_main=toast_main,
        toast_badge=toast_badge,
        fallback_e2t_ms=fallback_e2t_ms,
    )
    if not hyp and doc_after != doc_before and fid not in ("V8_cmd_delete", "V8_cmd_undo", "V10_silence"):
        # Fallback: extract appended text from TextEdit
        hyp = doc_after[len(doc_before):].strip() if doc_after.startswith(doc_before) else doc_after.strip()
    metrics = compute_metrics(fx["text"], hyp)

    # Synthetic result_msg approximation for V8 commands in acoustic modes
    result_summary = str(vstats_dict.get("lastResultSummary") or "")
    v8_summary = result_summary or toast_main
    synth_res = None
    if fid == "V8_cmd_delete":
        synth_res = {"ok": len(doc_after) < len(doc_before), "summary": v8_summary}
    elif fid == "V8_cmd_undo":
        synth_res = {"ok": ("undid" in v8_summary.lower() or len(doc_after) > len(doc_before)), "summary": v8_summary}

    ok, note = evaluate_case_pass(fx, hyp, doc_before, doc_after, synth_res)

    entry: dict[str, Any] = {
        "id": fid,
        "group": grp,
        "mode": mode,
        "aec": aec_label,
        "durationMs": round(fx["stats48k"]["durationMs"], 1),
        "reference": fx["text"],
        "transcript": hyp,
        "textEditBefore": doc_before,
        "textEditAfter": doc_after,
        "metrics": metrics,
        "sawRecording": saw_recording,
        "uiHealthy": ui_healthy,
        "toastMain": toast_main,
        "toastBadge": toast_badge,
        "partialsCount": vstats_dict.get("partialsSeen", len(partials_seen)),
        "coldStartMs": vstats_dict.get("pttColdStartMs") or vstats_dict.get("coldStartMs"),
        "peakDbfs": vstats_dict.get("peakDbfs"),
        "rmsDbfs": vstats_dict.get("rmsDbfs"),
        "clipped": vstats_dict.get("clipped") or vstats_dict.get("clippedSamples"),
        "zeroChunkRatio": vstats_dict.get("zeroChunkRatio"),
        "voiceStatsResetSupported": has_reset,
        "voiceStatsRaw": vstats if vstats_dict else None,
        "sttMs": stt_ms,
        "endToTranscriptMs": end_to_transcript_ms,
        "endToTypedMs": end_to_typed_ms,
        "playMeta": play_meta,
        "ok": ok,
        "note": note,
    }
    return entry


# ---------------------------------------------------------------------------
# Mode A: Acoustic Mac Speaker -> Android Mic -> WSS -> TextEdit
# ---------------------------------------------------------------------------

def run_mode_acoustic_mac(fixtures: list[dict[str, Any]], aec_modes: list[str]) -> dict[str, Any]:
    prev_app = get_frontmost_app()
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    doc_opened = False
    h: ui.GlideUIHarness | None = None
    cases_out: list[dict[str, Any]] = []
    aec_notes: list[dict[str, Any]] = []

    try:
        h = ui.GlideUIHarness()
        st = h.wait_connected(timeout_s=10.0)
        assert st.get("connDot") == "ok" and not st.get("reconnecting"), f"WebView not healthy: {st}"

        h.click("voice_dictate")
        time.sleep(0.3)
        open_clean_textedit()
        doc_opened = True

        def play_mac_speaker(fx: dict[str, Any], poll_cb) -> dict[str, Any]:
            wav_path = ROOT / fx["wav48k"]
            proc = subprocess.Popen(["afplay", str(wav_path)])
            while proc.poll() is None:
                poll_cb()
                time.sleep(0.25)
            return {"player": "afplay", "rc": proc.returncode}

        for aec_mode in aec_modes:
            toggle_res = _set_audio_constraints(h, aec=(aec_mode == "on"))
            aec_notes.append({"aec": aec_mode, **toggle_res})
            for fx in fixtures:
                cases_out.append(_run_acoustic_case(h, fx, "acoustic-mac", play_mac_speaker, aec_label=aec_mode))

        h.click("voice_auto")
    finally:
        if h is not None:
            h.close()
        if doc_opened:
            close_textedit_temp(prev_app)
        subprocess.run(["pbcopy"], input=orig_clip, text=True, timeout=5)

    report = {
        "mode": "acoustic-mac",
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "aecModes": aec_notes,
        "summary": summarize_results(cases_out),
        "cases": cases_out,
    }
    report_path = OUT_DIR / "report_acoustic_mac.json"
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print_compact_table("Mode A (Acoustic Mac Speaker -> Android Mic)", cases_out, report_path)
    return report


# ---------------------------------------------------------------------------
# Mode B: Acoustic Android Speaker -> Android Mic -> WSS -> TextEdit
# ---------------------------------------------------------------------------

def _android_top_activity() -> str:
    try:
        out = subprocess.run(
            ["adb", "shell", "dumpsys", "activity", "activities"],
            capture_output=True, text=True, timeout=8,
        ).stdout
        for ln in out.splitlines():
            if "topResumedActivity" in ln or "mResumedActivity" in ln:
                return ln.strip()
    except Exception:
        pass
    return ""


def run_mode_acoustic_android(fixtures: list[dict[str, Any]], aec_modes: list[str]) -> dict[str, Any]:
    prev_app = get_frontmost_app()
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    doc_opened = False
    h: ui.GlideUIHarness | None = None
    cases_out: list[dict[str, Any]] = []
    aec_notes: list[dict[str, Any]] = []
    pushed_paths: list[str] = []

    try:
        h = ui.GlideUIHarness()
        st = h.wait_connected(timeout_s=10.0)
        assert st.get("connDot") == "ok" and not st.get("reconnecting"), f"WebView not healthy: {st}"

        # Push all selected 48 kHz WAVs to device Download folder
        for fx in fixtures:
            local_wav = ROOT / fx["wav48k"]
            remote_wav = f"/sdcard/Download/glide_loopback_{fx['id']}.wav"
            subprocess.run(["adb", "push", str(local_wav), remote_wav], check=True, capture_output=True, timeout=20)
            pushed_paths.append(remote_wav)

        h.click("voice_dictate")
        time.sleep(0.3)
        open_clean_textedit()
        doc_opened = True

        def play_android_speaker(fx: dict[str, Any], poll_cb) -> dict[str, Any]:
            remote_wav = f"/sdcard/Download/glide_loopback_{fx['id']}.wav"
            dur_s = fx["stats48k"]["durationMs"] / 1000.0
            top_before = _android_top_activity()
            # Try standard VIEW intent (may steal foreground; CDP background control keeps working).
            res = subprocess.run(
                [
                    "adb", "shell", "am", "start",
                    "-a", "android.intent.action.VIEW",
                    "-d", f"file://{remote_wav}",
                    "-t", "audio/wav",
                ],
                capture_output=True, text=True, timeout=10,
            )
            method = "am_view_file"
            if res.returncode != 0 or "Error" in (res.stdout + res.stderr):
                method = "media_play_keyevent_fallback"
                subprocess.run(["adb", "shell", "input", "keyevent", "KEYCODE_MEDIA_PLAY"], capture_output=True, timeout=5)

            top_during = _android_top_activity()
            fg_stolen = ("dev.glide.remote" not in top_during) and bool(top_during)

            end_t = time.monotonic() + dur_s + 0.15
            while time.monotonic() < end_t:
                poll_cb()
                time.sleep(0.25)

            return {
                "player": method,
                "rc": res.returncode,
                "foregroundStolen": fg_stolen,
                "topBefore": top_before,
                "topDuring": top_during,
                "stdout": res.stdout.strip()[:160],
                "stderr": res.stderr.strip()[:160],
            }

        for aec_mode in aec_modes:
            toggle_res = _set_audio_constraints(h, aec=(aec_mode == "on"))
            aec_notes.append({"aec": aec_mode, **toggle_res})
            for fx in fixtures:
                cases_out.append(_run_acoustic_case(h, fx, "acoustic-android", play_android_speaker, aec_label=aec_mode))

        h.click("voice_auto")
    finally:
        if h is not None:
            h.close()
        if doc_opened:
            close_textedit_temp(prev_app)
        if pushed_paths:
            subprocess.run(["adb", "shell", "rm", "-f", *pushed_paths], capture_output=True, timeout=15)
        subprocess.run(["pbcopy"], input=orig_clip, text=True, timeout=5)

    report = {
        "mode": "acoustic-android",
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "aecModes": aec_notes,
        "summary": summarize_results(cases_out),
        "cases": cases_out,
    }
    report_path = OUT_DIR / "report_acoustic_android.json"
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print_compact_table("Mode B (Acoustic Android Speaker -> Android Mic)", cases_out, report_path)
    return report


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def main() -> int:
    ap = argparse.ArgumentParser(description="Glide Voice Loopback Test Runner (Modes C, A, B)")
    ap.add_argument("--mode", choices=["digital", "acoustic-mac", "acoustic-android", "all"], required=True)
    ap.add_argument("--cases", default=None, help="Comma-separated group or fixture IDs, e.g. V1,V2,V4_long")
    ap.add_argument("--aec", choices=["on", "off", "both"], default="on")
    ap.add_argument("--host", default=tsw.TS_HOST)
    ap.add_argument("--skip-ui", action="store_true")
    args = ap.parse_args()

    manifest = load_manifest()
    fixtures = select_fixtures(manifest, args.cases)
    aec_modes = ["on", "off"] if args.aec == "both" else [args.aec]

    reports: list[dict[str, Any]] = []
    if args.mode in ("digital", "all"):
        reports.append(run_mode_digital(fixtures, host=args.host, skip_ui=args.skip_ui))
    if args.mode in ("acoustic-mac", "all"):
        reports.append(run_mode_acoustic_mac(fixtures, aec_modes=aec_modes))
    if args.mode in ("acoustic-android", "all"):
        reports.append(run_mode_acoustic_android(fixtures, aec_modes=aec_modes))

    all_ok = all(r["summary"]["failedCases"] == 0 for r in reports)
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
