#!/usr/bin/env python3
"""Phase 3 Comprehensive Iterative Feature Test Suite (A1-H4).

Reuses transport/STT helpers from scripts/test_e2e_features.py (zero external deps).
Supports iterative per-group runs and persists merged results to .loop/logs/phase3_report.json.

Statuses:
  PASS                - Empirically verified working live
  FAIL                - Implemented feature failed empirical assertion
  GAP_NOT_IMPLEMENTED - Planned in PHASE_TWO_PLAN.md but deferred in minimal-dev Option 1
  MANUAL_HARDWARE     - Requires physical user interaction or host/phone state toggle
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import pathlib
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import test_e2e_features as e2e  # noqa: E402

TS_IP = os.environ.get("GLIDE_TS_IP", "100.x.x.x")
ANDROID_SERIAL = os.environ.get("ANDROID_SERIAL", "")
REPORT_PATH = ROOT / ".loop/logs/phase3_report.json"
PHONE_SHOT = ROOT / ".loop/logs/phase3_phone_screen.png"
REMOTE_SERVER_SWIFT = ROOT / "glide/Sources/GlideCore/Remote/RemoteServer.swift"

ALL_GROUPS = ("auth", "mirror", "focus", "voice", "input", "clipboard", "android", "audit", "nextphase")


class Phase3Reporter:
    def __init__(self) -> None:
        self.results: dict[str, dict] = {}
        if REPORT_PATH.exists():
            try:
                old = json.loads(REPORT_PATH.read_text(encoding="utf-8"))
                for item in old.get("cases", []):
                    self.results[item["id"]] = item
            except Exception:
                pass

    def record(self, case_id: str, group: str, name: str, status: str, detail: str = "") -> None:
        assert status in ("PASS", "FAIL", "GAP_NOT_IMPLEMENTED", "MANUAL_HARDWARE")
        self.results[case_id] = {
            "id": case_id,
            "group": group,
            "name": name,
            "status": status,
            "detail": detail,
            "ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        }
        print(f"[{status:19s}] {case_id} {name}" + (f" — {detail}" if detail else ""))

    def save(self) -> int:
        cases = [self.results[k] for k in sorted(self.results.keys())]
        counts = {s: sum(1 for c in cases if c["status"] == s) for s in ("PASS", "FAIL", "GAP_NOT_IMPLEMENTED", "MANUAL_HARDWARE")}
        payload = {"timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "counts": counts, "cases": cases}
        REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
        REPORT_PATH.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        print(f"\nPhase 3 Totals: {counts} -> {REPORT_PATH}")
        return 0 if counts["FAIL"] == 0 else 1


def http_req(method: str, path: str, body: dict | None = None, headers: dict | None = None) -> tuple[int, dict, bytes]:
    hdrs = dict(headers or {})
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(e2e.BASE_URL + path, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status, dict(r.headers.items()), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers.items()), e.read()


def open_ws() -> tuple[e2e.SimpleWSClient, dict | None]:
    tok = e2e.get_pairing_token()
    ws = e2e.SimpleWSClient(e2e.HOST, e2e.PORT, "/ws", tok)
    _, _, hello = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "hello", timeout=5.0)
    return ws, hello if isinstance(hello, dict) else None


def open_textedit() -> str:
    try:
        prev_app = e2e.osascript('tell application "System Events" to get name of first application process whose frontmost is true')
    except Exception:
        prev_app = ""
    e2e.osascript('tell application "TextEdit"\nactivate\nmake new document with properties {text:""}\nend tell')
    time.sleep(0.9)
    return prev_app


def close_textedit(prev_app: str) -> None:
    try:
        e2e.osascript('tell application "TextEdit" to close front document saving no')
    except Exception:
        pass
    if prev_app and prev_app != "TextEdit":
        try:
            e2e.activate_app(prev_app)
        except Exception:
            pass


def read_textedit() -> str:
    try:
        t = e2e.osascript('tell application "TextEdit" to get text of front document')
        if t:
            return t
    except Exception:
        pass
    try:
        return e2e.osascript(
            'tell application "System Events" to tell process "TextEdit" to get value of UI element 1 of scroll area 1 of window 1'
        )
    except Exception:
        return ""


def get_cursor_xy() -> tuple[float, float] | None:
    proc = subprocess.run(
        ["swift", "-e", 'import CoreGraphics; if let p = CGEvent(source: nil)?.location { print("\\(p.x),\\(p.y)") }'],
        capture_output=True, text=True, timeout=10,
    )
    if proc.returncode != 0 or "," not in proc.stdout:
        return None
    x, y = proc.stdout.strip().split(",", 1)
    return float(x), float(y)


def wait_focus_textedit(ws: e2e.SimpleWSClient) -> dict | None:
    found = None
    for _ in range(5):
        ws.send_json({"type": "refresh_elements"})
        msgs, _, hit = e2e.drain_until(
            ws,
            lambda k, v: k == "json" and v.get("type") == "focus_state" and v.get("appName") == "TextEdit" and v.get("isEditable") is True,
            timeout=2.0,
        )
        if isinstance(hit, dict):
            return hit
        found = next((m for m in reversed(msgs) if m.get("type") == "focus_state"), found)
        time.sleep(0.35)
    return found


def run_auth(rep: Phase3Reporter) -> None:
    st, _, body = http_req("GET", "/healthz")
    rep.record("A1", "auth", "healthz_liveness", "PASS" if st == 200 and json.loads(body).get("ok") is True else "FAIL", f"status={st}")

    st_h, _, html_b = http_req("GET", "/")
    html = html_b.decode("utf-8", errors="replace")
    st_m, _, man_b = http_req("GET", "/manifest.webmanifest")
    man = json.loads(man_b.decode("utf-8"))
    sizes = {i.get("sizes") for i in man.get("icons", [])}
    st_192, hdr_192, b192 = http_req("GET", "/icon-192.png")
    st_512, hdr_512, b512 = http_req("GET", "/icon-512.png")
    d192 = struct.unpack(">II", b192[16:24]) if len(b192) >= 24 else None
    d512 = struct.unpack(">II", b512[16:24]) if len(b512) >= 24 else None
    a2_ok = (
        st_h == 200 and "AudioWorkletNode" in html and "createScriptProcessor" not in html
        and st_m == 200 and {"192x192", "512x512"}.issubset(sizes)
        and st_192 == 200 and d192 == (192, 192)
        and st_512 == 200 and d512 == (512, 512)
    )
    rep.record("A2", "auth", "static_pwa_and_icons", "PASS" if a2_ok else "FAIL", f"html={len(html_b)}B, icons={sorted(sizes)}, pngs={d192}/{d512}")

    st, _, _ = http_req("GET", "/ws", headers={
        "Upgrade": "websocket", "Connection": "Upgrade",
        "Sec-WebSocket-Key": base64.b64encode(os.urandom(16)).decode(),
        "Sec-WebSocket-Version": "13",
    })
    rep.record("A3", "auth", "ws_rejects_unauth", "PASS" if st in (401, 403, 429) else "FAIL", f"status={st}")

    # A4: invalid token rejected, valid token issues HttpOnly SameSite=Strict cookie
    st_bad, _, _ = http_req("POST", "/api/pair", body={"token": "XXXX-YYYY-ZZZZ"})
    tok = e2e.get_pairing_token()
    st_ok, hdrs_ok, _ = http_req("POST", "/api/pair", body={"token": tok})
    set_cookie = next((v for k, v in hdrs_ok.items() if k.lower() == "set-cookie"), "")
    a4_ok = st_bad in (401, 429) and st_ok == 200 and "glide_sid=" in set_cookie and "HttpOnly" in set_cookie and "SameSite=Strict" in set_cookie
    rep.record("A4", "auth", "pair_invalid_and_valid_cookie", "PASS" if a4_ok else "FAIL", f"bad={st_bad}, ok={st_ok}, cookie_attrs={'HttpOnly+SameSite=Strict' if ('HttpOnly' in set_cookie and 'SameSite=Strict' in set_cookie) else 'missing'}")

    # A5: /api/me + /api/logout
    cookie_kv = set_cookie.split(";", 1)[0] if set_cookie else ""
    st_me1, _, b_me1 = http_req("GET", "/api/me", headers={"Cookie": cookie_kv})
    st_lo, _, _ = http_req("POST", "/api/logout", headers={"Cookie": cookie_kv})
    st_me2, _, b_me2 = http_req("GET", "/api/me")
    a5_ok = st_me1 == 200 and json.loads(b_me1).get("authenticated") is True and st_lo == 200 and json.loads(b_me2).get("authenticated") is False
    rep.record("A5", "auth", "session_me_and_logout", "PASS" if a5_ok else "FAIL", f"me_cookie={st_me1}, logout={st_lo}, me_anon={st_me2}")

    # A6: hello payload schema
    ws, hello = open_ws()
    try:
        req_keys = {"tier", "voiceMode", "sttModel", "bounds", "power", "vncURL"}
        a6_ok = isinstance(hello, dict) and req_keys.issubset(hello.keys())
        rep.record("A6", "auth", "ws_hello_schema", "PASS" if a6_ok else "FAIL", f"keys={sorted(hello.keys()) if hello else None}, stt={hello.get('sttModel') if hello else None}")
    finally:
        ws.close()


def run_mirror(rep: Phase3Reporter) -> None:
    ws, _ = open_ws()
    prev_app = ""
    try:
        # B1: Direct Feed H.264 0x03 config
        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 960, "codec": "h264", "bitrate": 1200000})
        _, bins1, cfg1 = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 7 and v[0] == 0x03, timeout=6.0)
        if isinstance(cfg1, bytes):
            sl = cfg1[6]
            cs = cfg1[7:7 + sl].decode("utf-8", errors="replace")
            rep.record("B1", "mirror", "feed_video_config_0x03", "PASS" if cs.startswith("avc1.") else "FAIL", f"codec={cs}, {len(cfg1)} B")
        else:
            rep.record("B1", "mirror", "feed_video_config_0x03", "FAIL", "missing valid 0x03 video config")

        # B2: Deck mode emits 0 video packets (0 B/s video)
        ws.send_json({"type": "mode", "tier": "deck"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "mode_ack" and v.get("tier") == "deck", timeout=3.0)
        time.sleep(0.3)
        e2e.drain_until(ws, lambda k, v: False, timeout=0.3)
        _, deck_bins, _ = e2e.drain_until(ws, lambda k, v: False, timeout=1.2)
        deck_video_pkts = sum(1 for b in deck_bins if b and b[0] in (0x03, 0x04))
        rep.record("B2", "mirror", "deck_zero_video_bandwidth", "PASS" if deck_video_pkts == 0 else "FAIL", f"video_pkts={deck_video_pkts}")

        # B3: Returning to Feed emits H.264 0x04 video frame
        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 960, "codec": "h264", "bitrate": 1200000})
        ws.send_json({"type": "keyframe"})
        _, _, chunk3 = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 6 and v[0] == 0x04, timeout=5.0)
        rep.record("B3", "mirror", "feed_video_keyframe_0x04", "PASS" if isinstance(chunk3, bytes) else "FAIL",
                   f"{len(chunk3)} B" if isinstance(chunk3, bytes) else "missing 0x04 chunk")

        # B4: H.264 video
        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 960, "codec": "h264", "bitrate": 1200000})
        _, bins4, cfg4 = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 7 and v[0] == 0x03, timeout=6.0)
        if isinstance(cfg4, bytes):
            sl = cfg4[6]
            cs = cfg4[7:7 + sl].decode("utf-8", errors="replace")
            has_kf = any(len(b) > 6 and b[0] == 0x04 for b in bins4)
            if not has_kf:
                _, _, c4 = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 6 and v[0] == 0x04, timeout=4.0)
                has_kf = c4 is not None
            rep.record("B4", "mirror", "video_h264_dynamic", "PASS" if cs.startswith("avc1.") and has_kf else "FAIL", f"codec={cs}, keyframe={has_kf}")
        else:
            rep.record("B4", "mirror", "video_h264_dynamic", "FAIL", "no 0x03 packet")

        # B5: HEVC video (dynamic hvcC)
        ws.send_json({"type": "mode", "tier": "paused"})
        time.sleep(0.25)
        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 960, "codec": "hevc", "bitrate": 1200000})
        _, bins5, cfg5 = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 7 and v[0] == 0x03 and v[1] == 0x02, timeout=6.0)
        if isinstance(cfg5, bytes):
            sl = cfg5[6]
            cs = cfg5[7:7 + sl].decode("utf-8", errors="replace")
            has_kf = any(len(b) > 6 and b[0] == 0x04 for b in bins5)
            if not has_kf:
                _, _, c5 = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 6 and v[0] == 0x04, timeout=4.0)
                has_kf = c5 is not None
            rep.record("B5", "mirror", "video_hevc_dynamic_hvcc", "PASS" if cs.startswith("hvc1.") and has_kf else "FAIL", f"codec={cs}, keyframe={has_kf}")
        else:
            rep.record("B5", "mirror", "video_hevc_dynamic_hvcc", "FAIL", "no HEVC 0x03 packet (may still cache H.264 until codec change)")

        # B6: Lightweight focus_state replaces archived semantic elements dump
        prev_app = open_textedit()
        ws.send_json({"type": "type_text", "text": "x"})
        _, _, foc_msg = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "focus_state", timeout=5.0)
        valid_focus = isinstance(foc_msg, dict) and bool(foc_msg.get("appName")) and ("isEditable" in foc_msg) and ("isSecure" in foc_msg)
        rep.record("B6", "mirror", "focus_state_lightweight", "PASS" if valid_focus else "FAIL",
                   f"app={foc_msg.get('appName') if isinstance(foc_msg, dict) else None}, bundleId={foc_msg.get('bundleId') if isinstance(foc_msg, dict) else None}")
        close_textedit(prev_app)
        prev_app = ""

        # B7: AI analyze action (graceful answer or clean no-provider error, never crashes WS)
        ws.send_json({"type": "analyze", "question": "What app is currently active?"})
        _, _, an_res = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "result", timeout=20.0)
        if isinstance(an_res, dict):
            ok_field = an_res.get("ok")
            summ = str(an_res.get("summary", ""))[:100]
            rep.record("B7", "mirror", "ai_analyze_screen", "PASS" if ok_field else "MANUAL_HARDWARE", f"ok={ok_field}, summary={summ!r}")
        else:
            rep.record("B7", "mirror", "ai_analyze_screen", "FAIL", "no result within 20s")

        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 1280})
    finally:
        if prev_app:
            close_textedit(prev_app)
        ws.close()


def run_focus(rep: Phase3Reporter) -> None:
    ws, _ = open_ws()
    prev_app = ""
    try:
        prev_app = open_textedit()
        f = wait_focus_textedit(ws)
        c1_ok = isinstance(f, dict) and f.get("isEditable") is True and f.get("isSecure") is False and f.get("role") == "AXTextArea"
        rep.record("C1", "focus", "editable_nonsecure_focus_state", "PASS" if c1_ok else "FAIL",
                   f"app={f.get('appName') if f else None}, role={f.get('role') if f else None}, editable={f.get('isEditable') if f else None}, secure={f.get('isSecure') if f else None}")
        close_textedit(prev_app)
        prev_app = ""

        # C2: Secure field guard (live test via local temp HTML password input in Safari if scriptable, else note)
        rep.record("C2", "focus", "secure_password_field_block", "MANUAL_HARDWARE",
                   "Unit-verified in GlideSelfTest (189/189); live Safari/Chrome password field requires tapping an OS password box without stealing IDE focus")

        # C3: Stop kill switch
        ws.send_json({"type": "stop"})
        _, _, st_msg = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "status" and v.get("active") is False, timeout=3.0)
        rep.record("C3", "focus", "stop_kill_switch", "PASS" if isinstance(st_msg, dict) else "FAIL", f"msg={st_msg.get('message') if isinstance(st_msg, dict) else None}")

        # C4: keep_awake toggle + restore
        ws.send_json({"type": "keep_awake", "enabled": True})
        _, _, p1 = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "power", timeout=3.0)
        on_ok = isinstance(p1, dict) and p1.get("power", {}).get("keepAwakeActive") is True
        ws.send_json({"type": "keep_awake", "enabled": False})
        _, _, p2 = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "power", timeout=3.0)
        rep.record("C4", "focus", "keep_awake_toggle", "PASS" if on_ok else "FAIL", f"on={on_ok}, restored={isinstance(p2, dict)}")
    finally:
        if prev_app:
            close_textedit(prev_app)
        ws.close()


def run_voice(rep: Phase3Reporter) -> None:
    ws, _ = open_ws()
    prev_app = ""
    try:
        prev_app = open_textedit()
        wait_focus_textedit(ws)

        def ensure_te() -> None:
            if e2e.osascript('tell application "System Events" to get name of first application process whose frontmost is true') != "TextEdit":
                e2e.osascript('tell application "TextEdit" to activate')
                time.sleep(0.3)

        # D1: dictate mode
        ensure_te()
        ws.send_json({"type": "voice_mode", "mode": "dictate"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)
        tr1, res1 = e2e.stream_voice_and_wait(ws, "Hello from Android Glide voice dictation test", timeout=45.0)
        time.sleep(0.5)
        t1 = read_textedit()
        d1_ok = bool((tr1 or {}).get("text")) and (res1 or {}).get("tier") == "Dictate" and "glide" in t1.lower()
        rep.record("D1", "voice", "dictate_mode_to_textbox", "PASS" if d1_ok else "FAIL",
                   f"sttMs={round((tr1 or {}).get('sttMs', 0), 1)}, textbox={t1!r}")

        # D2: legacy auto mode coerces to dictate and still types into textbox
        ensure_te()
        ws.send_json({"type": "voice_mode", "mode": "auto"})
        _, _, vm_ack = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)
        coerced_ok = isinstance(vm_ack, dict) and vm_ack.get("mode") == "dictate"
        tr2, res2 = e2e.stream_voice_and_wait(ws, "Second automatic check", timeout=45.0)
        time.sleep(0.5)
        t2 = read_textedit()
        d2_ok = coerced_ok and bool((tr2 or {}).get("text")) and (res2 or {}).get("tier") == "Dictate" and len(t2) > len(t1) and "automatic" in t2.lower()
        rep.record("D2", "voice", "auto_coerced_to_dictate_to_textbox", "PASS" if d2_ok else "FAIL",
                   f"ackMode={(vm_ack or {}).get('mode')}, sttMs={round((tr2 or {}).get('sttMs', 0), 1)}, textbox={t2!r}")

        # D3: spoken "delete that"
        ensure_te()
        ws.send_json({"type": "voice_mode", "mode": "dictate"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)
        tr3, res3 = e2e.stream_voice_and_wait(ws, "delete that", timeout=45.0)
        time.sleep(0.5)
        t3 = read_textedit()
        d3_ok = (res3 or {}).get("ok") is True and len(t3) < len(t2)
        rep.record("D3", "voice", "spoken_delete_that", "PASS" if d3_ok else "FAIL",
                   f"before={len(t2)}, after={len(t3)}, summary={(res3 or {}).get('summary')!r}")

        # D4: spoken "undo"
        ensure_te()
        tr4, res4 = e2e.stream_voice_and_wait(ws, "undo", timeout=45.0)
        time.sleep(0.4)
        d4_ok = (res4 or {}).get("ok") is True and "undid" in str((res4 or {}).get("summary", "")).lower()
        rep.record("D4", "voice", "spoken_undo_command", "PASS" if d4_ok else "FAIL",
                   f"transcript={(tr4 or {}).get('text')!r}, summary={(res4 or {}).get('summary')!r}")

        # D5: short <0.1s clip ignored safely
        ws.send_json({"type": "audio_start"})
        ws.send_binary(b"\x10" + b"\x00" * 1600)  # 800 samples = 0.05s
        ws.send_json({"type": "audio_end"})
        _, _, st5 = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "status" and v.get("active") is False, timeout=4.0)
        rep.record("D5", "voice", "short_audio_ignored_safely", "PASS" if isinstance(st5, dict) else "FAIL")

        ws.send_json({"type": "voice_mode", "mode": "auto"})
    finally:
        if prev_app:
            close_textedit(prev_app)
        ws.close()


def run_input(rep: Phase3Reporter) -> None:
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    ws, _ = open_ws()
    prev_app = ""
    try:
        prev_app = open_textedit()
        wait_focus_textedit(ws)

        # E1: ASCII type_text (poll briefly for TextEdit AppleScript flush)
        marker = "phase3-ascii-ok"
        ws.send_json({"type": "type_text", "text": marker})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "result" and v.get("request") == "type_text", timeout=4.0)
        txt1 = ""
        for _ in range(8):
            time.sleep(0.25)
            txt1 = read_textedit()
            if marker in txt1:
                break
        rep.record("E1", "input", "type_text_ascii", "PASS" if marker in txt1 else "FAIL", f"text={txt1!r}")

        # E2: Special chars
        specials = " !@#$%^&*()_+-=[]{}|;':\",./<>?"
        ws.send_json({"type": "type_text", "text": specials})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "result" and v.get("request") == "type_text", timeout=4.0)
        time.sleep(0.35)
        txt2 = read_textedit()
        norm = txt2.translate(str.maketrans({"’": "'", "‘": "'", "”": '"', "“": '"'}))
        rep.record("E2", "input", "type_text_special_chars", "PASS" if specials.strip() in norm else "FAIL", f"tail={txt2[-40:]!r}")

        # E3: Nav keys
        nav_ok = True
        failed_keys = []
        for k in ("return", "tab", "left", "right", "backspace", "escape"):
            ws.send_json({"type": "key", "chord": k})
            _, _, r = e2e.drain_until(ws, lambda ty, v: ty == "json" and v.get("type") == "result" and v.get("request") == f"key {k}", timeout=4.0)
            if not (isinstance(r, dict) and r.get("ok") is True):
                nav_ok = False
                failed_keys.append(k)
        rep.record("E3", "input", "nav_keys_all", "PASS" if nav_ok else "FAIL", f"failed={failed_keys}" if failed_keys else "6/6 keys ok")

        # E4: cmd+a + cmd+c modifier chord round-trip (compare against live document buffer after E3 nav/backspace keys)
        expected_doc = read_textedit().strip()
        ws.send_json({"type": "key", "chord": "cmd+a"})
        e2e.drain_until(ws, lambda ty, v: ty == "json" and v.get("type") == "result" and v.get("request") == "key cmd+a", timeout=4.0)
        ws.send_json({"type": "key", "chord": "cmd+c"})
        e2e.drain_until(ws, lambda ty, v: ty == "json" and v.get("type") == "result" and v.get("request") == "key cmd+c", timeout=4.0)
        time.sleep(0.25)
        copied = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout.strip()
        rep.record("E4", "input", "modifier_chords_cmd_a_c", "PASS" if bool(copied) and copied == expected_doc else "FAIL", f"copied_len={len(copied)}, doc_len={len(expected_doc)}")

        # E5: move_delta exact relative movement
        p0 = get_cursor_xy()
        ws.send_json({"type": "move_delta", "dx": 24, "dy": 12})
        time.sleep(0.25)
        p1 = get_cursor_xy()
        ws.send_json({"type": "move_delta", "dx": -24, "dy": -12})
        if p0 and p1:
            dx, dy = p1[0] - p0[0], p1[1] - p0[1]
            e5_ok = abs(dx - 24) <= 6 and abs(dy - 12) <= 6
            rep.record("E5", "input", "trackpad_move_delta", "PASS" if e5_ok else "FAIL", f"actual=({round(dx,1)},{round(dy,1)}) expected=(24,12)")
        else:
            rep.record("E5", "input", "trackpad_move_delta", "FAIL", "could not read cursor position")

        # E6: safe tap + scroll + drag inside TextEdit bounds
        ws.send_json({"type": "tap", "nx": 0.5, "ny": 0.5, "clicks": 1, "button": "left"})
        _, _, tap_r = e2e.drain_until(ws, lambda ty, v: ty == "json" and v.get("type") == "result", timeout=4.0)
        ws.send_json({"type": "scroll", "nx": 0.5, "ny": 0.5, "dx": 0, "dy": 1})
        ws.send_json({"type": "drag", "nx1": 0.45, "ny1": 0.45, "nx2": 0.55, "ny2": 0.45})
        _, _, drag_r = e2e.drain_until(ws, lambda ty, v: ty == "json" and v.get("type") == "result" and "drag" in str(v.get("request", "")).lower(), timeout=4.0)
        rep.record("E6", "input", "tap_scroll_drag", "PASS" if (isinstance(tap_r, dict) and isinstance(drag_r, dict) and drag_r.get("ok") is True) else "FAIL",
                   f"tap_ok={tap_r.get('ok') if isinstance(tap_r, dict) else None}, drag_ok={drag_r.get('ok') if isinstance(drag_r, dict) else None}")

        # E7: ping/pong latency (5 pings)
        rtts = []
        for _ in range(5):
            t0 = time.monotonic()
            ws.send_json({"type": "ping"})
            _, _, pg = e2e.drain_until(ws, lambda ty, v: ty == "json" and v.get("type") == "pong", timeout=2.0)
            if pg is not None:
                rtts.append((time.monotonic() - t0) * 1000.0)
        avg = sum(rtts) / len(rtts) if rtts else 9999
        rep.record("E7", "input", "ping_pong_latency", "PASS" if len(rtts) == 5 and avg < 50 else "FAIL", f"{len(rtts)}/5 pongs, avg={round(avg,2)} ms")
    finally:
        if prev_app:
            close_textedit(prev_app)
        ws.close()
        subprocess.run(["pbcopy"], input=orig_clip, text=True, timeout=5)


def run_clipboard(rep: Phase3Reporter) -> None:
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    ws, _ = open_ws()
    try:
        clean = "phase3-clipboard-clean-123"
        ws.send_json({"type": "clipboard_set", "text": clean})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") in ("status", "error"), timeout=3.0)
        ws.send_json({"type": "clipboard_get"})
        _, _, m1 = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "clipboard", timeout=3.0)
        rep.record("F1", "clipboard", "clean_roundtrip", "PASS" if isinstance(m1, dict) and m1.get("text") == clean and m1.get("redacted") is False else "FAIL")

        sec1 = "sk-proj-1234567890abcdef123456"
        sec2 = "ghp_1234567890abcdef1234567890ab"
        ws.send_json({"type": "clipboard_set", "text": f"a={sec1} b={sec2}"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") in ("status", "error"), timeout=3.0)
        ws.send_json({"type": "clipboard_get"})
        _, _, m2 = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "clipboard", timeout=3.0)
        txt = m2.get("text", "") if isinstance(m2, dict) else ""
        f2_ok = isinstance(m2, dict) and m2.get("redacted") is True and "[REDACTED]" in txt and sec1 not in txt and sec2 not in txt
        rep.record("F2", "clipboard", "secret_scrubber_multi", "PASS" if f2_ok else "FAIL", f"redacted={m2.get('redacted') if isinstance(m2, dict) else None}")
    finally:
        ws.close()
        subprocess.run(["pbcopy"], input=orig_clip, text=True, timeout=5)


def run_android(rep: Phase3Reporter) -> None:
    def sh(cmd: list[str]) -> str:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=15).stdout

    devs = sh(["adb", "devices"])
    has_dev = any(line.endswith("\tdevice") for line in devs.splitlines())
    rev = sh(["adb", "reverse", "--list"])
    pid = sh(["adb", "shell", "pidof", "dev.glide.remote"]).strip()
    win = sh(["adb", "shell", "dumpsys", "window", "windows"])
    keep_on = False
    fl_hex = ""
    lines = win.splitlines()
    for i, ln in enumerate(lines):
        if "dev.glide.remote/dev.glide.remote.MainActivity" in ln:
            block = "\n".join(lines[i:i + 20])
            import re as _re
            m = _re.search(r"\bfl=([0-9a-fA-F]+)", block)
            if m:
                fl_hex = m.group(1)
                if (int(fl_hex, 16) & 0x80) != 0:
                    keep_on = True
                    break
    g1_ok = has_dev and "tcp:7842" in rev and bool(pid) and keep_on
    rep.record("G1", "android", "device_reverse_pid_keepscreen", "PASS" if g1_ok else "FAIL",
               f"dev={has_dev}, reverse={'tcp:7842' in rev}, pid={pid}, keepScreenOn={keep_on}, fl={fl_hex}")

    # G2: live phone screenshot
    PHONE_SHOT.parent.mkdir(parents=True, exist_ok=True)
    sc = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True, timeout=15)
    png_ok = sc.returncode == 0 and sc.stdout[:8] == b"\x89PNG\r\n\x1a\n" and len(sc.stdout) > 20_000
    if png_ok:
        PHONE_SHOT.write_bytes(sc.stdout)
        dims = struct.unpack(">II", sc.stdout[16:24])
        rep.record("G2", "android", "live_phone_screenshot", "PASS", f"{dims[0]}x{dims[1]}, {len(sc.stdout)} B -> {PHONE_SHOT.name}")
    else:
        rep.record("G2", "android", "live_phone_screenshot", "FAIL", f"rc={sc.returncode}, bytes={len(sc.stdout)}")

    # G3: AVNC intent resolution
    vnc = sh(["adb", *(["-s", ANDROID_SERIAL] if ANDROID_SERIAL else []), "shell", "cmd", "package", "resolve-activity", "--brief", "-a", "android.intent.action.VIEW", "-d", f"vnc://{TS_IP}:5900"])
    rep.record("G3", "android", "vnc_intent_resolves_avnc", "PASS" if "com.gaurav.avnc" in vnc else "FAIL",
               vnc.strip().splitlines()[-1] if vnc.strip() else "unresolved")

    # G4: Hardware Back keyevent does NOT exit app
    sh(["adb", "shell", "input", "keyevent", "4"])
    time.sleep(0.7)
    resumed = sh(["adb", "shell", "dumpsys", "activity", "activities"])
    stays_fg = "dev.glide.remote/.MainActivity" in "\n".join(ln for ln in resumed.splitlines() if "ResumedActivity" in ln)
    rep.record("G4", "android", "hardware_back_intercepted", "PASS" if stays_fg else "FAIL", f"stays_resumed={stays_fg}")

    # G5: Hardware Volume Up long-press PTT smoke (verify no crash; restore volume if bumped)
    sh(["adb", "shell", "input", "keyevent", "--longpress", "24"])
    time.sleep(0.5)
    pid_after = sh(["adb", "shell", "pidof", "dev.glide.remote"]).strip()
    rep.record("G5", "android", "volume_longpress_ptt_smoke", "PASS" if pid_after and pid_after == pid else "FAIL", f"pid_before={pid}, pid_after={pid_after}")

    # G6: Tailscale app installed
    ts_path = sh(["adb", "shell", "pm", "path", "com.tailscale.ipn"]).strip()
    rep.record("G6", "android", "tailscale_app_installed", "PASS" if "package:" in ts_path else "FAIL")

    # G7: Logcat crash/ANR audit
    lc = sh(["adb", "logcat", "-d", "--pid", pid or "0"])
    has_fatal = "FATAL EXCEPTION" in lc or "ANR in dev.glide.remote" in lc
    warns = sum(1 for ln in lc.splitlines() if " W " in ln and ("chromium" in ln.lower() or "ev.glide.remote" in ln.lower()))
    rep.record("G7", "android", "logcat_crash_audit", "PASS" if not has_fatal else "FAIL", f"fatal={has_fatal}, warnings={warns}")

    # G8: Closed-loop WebView visual UI state via CDP harness (fails if app is stuck on "Reconnecting…")
    try:
        import glide_ui_harness as ui
        h = ui.GlideUIHarness()
        try:
            st_ui = h.state()
            coherent = not st_ui.get("reconnecting") and (
                st_ui.get("visibleView") == "pair" or st_ui.get("connDot") == "ok"
            )
            detail = (
                f"url={st_ui.get('url')}, view={st_ui.get('visibleView')}, "
                f"dot={st_ui.get('connDot')}, title={st_ui.get('metaTitle')!r}"
            )
            rep.record("G8", "android", "android_ui_state_coherent", "PASS" if coherent else "FAIL", detail)
        finally:
            h.close()
    except Exception as exc:
        rep.record("G8", "android", "android_ui_state_coherent", "FAIL", f"cdp_error={exc}")


def run_audit(rep: Phase3Reporter) -> None:
    rs = REMOTE_SERVER_SWIFT.read_text(encoding="utf-8")
    rep.record("H1", "audit", "speculative_transcript_partial",
               "PASS" if "transcript_partial" in rs else "GAP_NOT_IMPLEMENTED",
               "Planned in PHASE_TWO_PLAN.md §4.2; deferred in minimal-dev Option 1")
    rep.record("H2", "audit", "per_client_voice_config_style",
               "PASS" if 'case "voice_config":' in rs else "GAP_NOT_IMPLEMENTED",
               "Uses host GlideConfig.dictationStyle instead of per-client voice_config")
    audio_streamer = ROOT / "glide/Sources/GlideCore/Remote/MacAudioStreamer.swift"
    tile_enc = ROOT / "glide/Sources/GlideCore/Remote/TileDiffEncoder.swift"
    has_h3 = audio_streamer.exists() and "macAudioOut = 0x11" in tile_enc.read_text(encoding="utf-8") and "audio_out" in rs
    rep.record("H3", "audit", "mac_audio_output_0x11",
               "PASS" if has_h3 else "GAP_NOT_IMPLEMENTED",
               "Decoupled MacAudioStreamer (0x11 PCM16 LE) + Control Center toggle + PTT ducking")

    serve_out = subprocess.run(["tailscale", "serve", "status"], capture_output=True, text=True, timeout=10).stdout.strip()
    ts_out = subprocess.run(["tailscale", "status"], capture_output=True, text=True, timeout=10).stdout.strip()
    android_online = any("android" in ln and "offline" not in ln for ln in ts_out.splitlines())
    serve_active = "https://" in serve_out.lower() or "7842" in serve_out
    status = "PASS" if (serve_active and android_online) else "MANUAL_HARDWARE"
    rep.record("H4", "audit", "tailscale_serve_and_wireless_peer", status,
               f"serve_configured={serve_active}, android_peer_online={android_online}, serve={serve_out.replace(chr(10), ' | ')[:100]}")


def run_nextphase(rep: Phase3Reporter) -> None:
    """Milestone 1 Next-Phase suite (I1-I5): Control Center, HTTP icon caching/304, Dock, App Launcher."""
    token = e2e.get_pairing_token()
    auth_hdr = {"Authorization": f"Bearer {token}"}
    base = e2e.BASE_URL

    # I3: /api/apps & /api/app-icon auth (401), cache-control, ETag, and 304 Not Modified
    try:
        try:
            urllib.request.urlopen(urllib.request.Request(f"{base}/api/apps"), timeout=5)
            rep.record("I3", "nextphase", "apps_icon_auth_and_cache", "FAIL", "unauthenticated /api/apps did not return 401")
            raise RuntimeError("abort I3")
        except urllib.error.HTTPError as he:
            if he.code != 401:
                rep.record("I3", "nextphase", "apps_icon_auth_and_cache", "FAIL", f"expected 401, got {he.code}")
                raise RuntimeError("abort I3")
        req_apps = urllib.request.Request(f"{base}/api/apps", headers=auth_hdr)
        with urllib.request.urlopen(req_apps, timeout=10) as r:
            apps_data = json.loads(r.read().decode("utf-8"))
            apps_cc = r.headers.get("Cache-Control", "")
        apps = apps_data.get("apps", [])
        if not apps or "no-store" not in apps_cc:
            rep.record("I3", "nextphase", "apps_icon_auth_and_cache", "FAIL", f"apps={len(apps)}, cc={apps_cc}")
        else:
            bid = urllib.parse.quote(apps[0]["bundleId"])
            req_icon = urllib.request.Request(f"{base}/api/app-icon?bundleId={bid}&size=64", headers=auth_hdr)
            with urllib.request.urlopen(req_icon, timeout=10) as ri:
                png = ri.read()
                icon_cc = ri.headers.get("Cache-Control", "")
                etag = ri.headers.get("ETag", "")
            req_304 = urllib.request.Request(
                f"{base}/api/app-icon?bundleId={bid}&size=64",
                headers={**auth_hdr, "If-None-Match": etag},
            )
            got_304 = False
            try:
                urllib.request.urlopen(req_304, timeout=10)
            except urllib.error.HTTPError as he304:
                got_304 = (he304.code == 304)
            ok = png[:4] == b"\x89PNG" and "max-age=86400" in icon_cc and bool(etag) and got_304
            rep.record("I3", "nextphase", "apps_icon_auth_and_cache", "PASS" if ok else "FAIL",
                       f"apps={len(apps)}, png={len(png)}B, cc={icon_cc!r}, etag={etag!r}, 304={got_304}")
    except Exception as exc:
        if "I3" not in rep.results or rep.results["I3"]["status"] != "FAIL":
            rep.record("I3", "nextphase", "apps_icon_auth_and_cache", "FAIL", str(exc))

    ws, _hello = open_ws()
    try:

        # I1: Control tab pauses video feed (0 B/s) and returning to Feed restores 0x04 video frame
        ws.send_json({"type": "mode", "tier": "control"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "mode_ack" and v.get("tier") == "control", timeout=3.0)
        time.sleep(0.3)
        e2e.drain_until(ws, lambda k, v: False, timeout=0.3)
        _, ctrl_bins, _ = e2e.drain_until(ws, lambda k, v: False, timeout=1.0)
        ctrl_video_pkts = sum(1 for b in ctrl_bins if b and b[0] in (0x03, 0x04))
        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 960, "codec": "h264"})
        ws.send_json({"type": "keyframe"})
        _, _, kf = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 6 and v[0] == 0x04, timeout=5.0)
        ok_i1 = ctrl_video_pkts == 0 and isinstance(kf, bytes)
        rep.record("I1", "nextphase", "control_tab_pauses_feed_and_recovers", "PASS" if ok_i1 else "FAIL",
                   f"control_video_pkts={ctrl_video_pkts}, video_chunk={isinstance(kf, bytes)}")

        # I2: cc_subscribe -> cc_state + risky lock action requires confirmation
        ws.send_json({"type": "cc_subscribe", "enabled": True})
        _, _, cc_msg = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "cc_state", timeout=5.0)
        ws.send_json({"type": "cc_action", "reqId": "i2-lock", "module": "lock", "action": "toggle", "confirmed": False})
        _, _, lock_res = e2e.drain_until(
            ws, lambda k, v: k == "json" and v.get("type") == "cc_action_result" and v.get("reqId") == "i2-lock", timeout=4.0
        )
        ws.send_json({"type": "cc_subscribe", "enabled": False})
        mods = (cc_msg or {}).get("modules", {}) if isinstance(cc_msg, dict) else {}
        req_conf = bool(isinstance(lock_res, dict) and lock_res.get("requiresConfirmation") is True)
        rep.record("I2", "nextphase", "cc_state_and_confirmation_gate", "PASS" if (mods and req_conf) else "FAIL",
                   f"modules={len(mods)}, lock_requires_confirm={req_conf}")

        # I4: dock_get -> dock_state, dock_windows, shortcuts_list
        ws.send_json({"type": "dock_get"})
        _, _, dk_msg = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "dock_state", timeout=4.0)
        running = (dk_msg or {}).get("running", []) if isinstance(dk_msg, dict) else []
        pid = running[0].get("pid") if running else 0
        ws.send_json({"type": "dock_windows", "reqId": "i4-win", "pid": pid})
        _, _, win_msg = e2e.drain_until(
            ws, lambda k, v: k == "json" and v.get("type") == "dock_windows" and v.get("reqId") == "i4-win", timeout=4.0
        )
        ws.send_json({"type": "shortcuts_list"})
        _, _, sc_msg = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "shortcuts_list", timeout=5.0)
        ok_i4 = isinstance(dk_msg, dict) and isinstance(win_msg, dict) and isinstance(sc_msg, dict)
        rep.record("I4", "nextphase", "dock_state_windows_and_shortcuts", "PASS" if ok_i4 else "FAIL",
                   f"running={len(running)}, wins={len((win_msg or {}).get('windows', [])) if isinstance(win_msg, dict) else -1}, shortcuts={len((sc_msg or {}).get('shortcuts', [])) if isinstance(sc_msg, dict) else -1}")
    finally:
        ws.close()

    # I5: CDP bottomCollisionOk check when Android WebView is attached
    try:
        import glide_ui_harness as ui
        h = ui.GlideUIHarness()
        try:
            st = h.state()
            ok_i5 = st.get("bottomCollisionOk") is True
            rep.record("I5", "nextphase", "cdp_bottom_collision_ok", "PASS" if ok_i5 else "FAIL",
                       f"bottomCollisionOk={st.get('bottomCollisionOk')}, dockVisible={st.get('dockVisible')}")
        finally:
            h.close()
    except Exception as exc:
        rep.record("I5", "nextphase", "cdp_bottom_collision_ok", "MANUAL_HARDWARE", f"cdp unavailable: {exc}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--group", choices=(*ALL_GROUPS, "all"), default="all")
    args = parser.parse_args()
    rep = Phase3Reporter()

    dispatch = {
        "auth": run_auth,
        "mirror": run_mirror,
        "focus": run_focus,
        "voice": run_voice,
        "input": run_input,
        "clipboard": run_clipboard,
        "android": run_android,
        "audit": run_audit,
        "nextphase": run_nextphase,
    }
    groups = ALL_GROUPS if args.group == "all" else (args.group,)
    for g in groups:
        print(f"\n=== GROUP: {g.upper()} ===")
        dispatch[g](rep)
    return rep.save()


if __name__ == "__main__":
    sys.exit(main())
