#!/usr/bin/env python3
"""Wireless Tailscale HTTPS/WSS End-to-End Verification Suite (zero external deps).

Verifies real TLS HTTPS + WSS through Tailscale Serve:
  https://<your-mac>.<your-tailnet>.ts.net -> http://127.0.0.1:7842
"""
from __future__ import annotations

import base64
import hashlib
import json
import os
import pathlib
import socket
import ssl
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import test_e2e_features as e2e  # noqa: E402

TS_HOST = os.environ.get("GLIDE_TS_HOST", "your-mac.your-tailnet.ts.net")
TS_IP = os.environ.get("GLIDE_TS_IP", "100.x.x.x")
ANDROID_SERIAL = os.environ.get("ANDROID_SERIAL", "")
TS_BASE = f"https://{TS_HOST}"
REPORT_PATH = ROOT / ".loop/logs/tailscale_wireless_report.json"


def _adb(*args: str) -> list[str]:
    return ["adb", *(["-s", ANDROID_SERIAL] if ANDROID_SERIAL else []), *args]


class TLSWSClient(e2e.SimpleWSClient):
    """TLS-wrapped RFC 6455 client over Tailscale Serve HTTPS/WSS."""

    def __init__(self, host: str, port: int, path: str, token: str):
        raw = socket.create_connection((host, port), timeout=10)
        ctx = ssl.create_default_context()
        self.sock = ctx.wrap_socket(raw, server_hostname=host)
        self.sock.settimeout(8.0)
        self.buf = bytearray()
        ws_key = base64.b64encode(os.urandom(16)).decode("ascii")
        expected_accept = base64.b64encode(
            hashlib.sha1((ws_key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
        ).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {ws_key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n"
            f"Authorization: Bearer {token}\r\n"
            f"\r\n"
        )
        self.sock.sendall(req.encode("utf-8"))
        head = b""
        while b"\r\n\r\n" not in head:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("EOF during WSS handshake")
            head += chunk
        hdr_bytes, rest = head.split(b"\r\n\r\n", 1)
        hdr_text = hdr_bytes.decode("latin1")
        if "101" not in hdr_text.splitlines()[0]:
            raise ConnectionError(f"WSS upgrade failed: {hdr_text.splitlines()[0]}")
        if expected_accept not in hdr_text:
            raise ConnectionError("Invalid Sec-WebSocket-Accept header")
        self.buf.extend(rest)


def https_req(method: str, path: str, body: dict | None = None, headers: dict | None = None) -> tuple[int, dict, bytes]:
    hdrs = dict(headers or {})
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(TS_BASE + path, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=8) as r:
            return r.status, dict(r.headers.items()), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers.items()), e.read()


def main() -> int:
    tests = []

    def rec(name: str, ok: bool, detail: str = "") -> None:
        tests.append({"name": name, "ok": ok, "detail": detail})
        print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f" — {detail}" if detail else ""))

    # 1. Android Tailscale peer online + tun0 + no adb reverse
    ts_status = subprocess.run(["tailscale", "status"], capture_output=True, text=True, timeout=10).stdout
    peer_online = any("android" in ln and "offline" not in ln for ln in ts_status.splitlines())
    rec("tailscale_android_peer_online", peer_online)

    rev = subprocess.run(_adb("reverse", "--list"), capture_output=True, text=True, timeout=10).stdout.strip()
    rec("adb_reverse_removed", "7842" not in rev, f"reverse={rev!r}")

    ping = subprocess.run(_adb("shell", "ping", "-c", "3", "-W", "2", TS_HOST), capture_output=True, text=True, timeout=15).stdout
    rec("android_magicdns_ping", "0% packet loss" in ping, next((ln for ln in ping.splitlines() if "rtt " in ln), ""))

    # 2. HTTPS TLS + Secure cookie + unauth WSS rejection
    st, _, body = https_req("GET", "/healthz")
    rec("https_healthz_tls", st == 200 and json.loads(body).get("ok") is True, f"status={st}")

    st_p, hdrs_p, _ = https_req("POST", "/api/pair", body={"token": e2e.get_pairing_token()})
    cookie = next((v for k, v in hdrs_p.items() if k.lower() == "set-cookie"), "")
    has_secure = all(a in cookie for a in ("HttpOnly", "SameSite=Strict", "Secure"))
    rec("https_pair_secure_cookie", st_p == 200 and has_secure, f"attrs_ok={has_secure}")

    # Raw TLS check so Connection/Upgrade hop-by-hop headers are preserved (urllib/http2 strips them)
    raw_u = socket.create_connection((TS_HOST, 443), timeout=8)
    tls_u = ssl.create_default_context().wrap_socket(raw_u, server_hostname=TS_HOST)
    tls_u.sendall((
        f"GET /ws HTTP/1.1\r\n"
        f"Host: {TS_HOST}\r\n"
        f"Upgrade: websocket\r\n"
        f"Connection: Upgrade\r\n"
        f"Sec-WebSocket-Key: {base64.b64encode(os.urandom(16)).decode()}\r\n"
        f"Sec-WebSocket-Version: 13\r\n\r\n"
    ).encode())
    resp_line = tls_u.recv(512).decode("latin1").splitlines()[0]
    tls_u.close()
    st_u = int(resp_line.split()[1]) if len(resp_line.split()) >= 2 and resp_line.split()[1].isdigit() else 0
    rec("wss_rejects_unauth", st_u in (401, 403, 429), f"status={st_u} ({resp_line})")

    # 3. Authenticated WSS: hello, Tailscale identity, RTT, tiles, video, voice dictation
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    ws = TLSWSClient(TS_HOST, 443, "/ws", e2e.get_pairing_token())
    prev_app = ""
    try:
        _, _, hello = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "hello", timeout=5.0)
        ts_login = hello.get("login") if isinstance(hello, dict) else None
        rec("wss_hello_and_identity", isinstance(hello, dict) and bool(hello.get("power")),
            f"login={ts_login}, stt={hello.get('sttModel') if isinstance(hello, dict) else None}, vncURL={hello.get('vncURL') if isinstance(hello, dict) else None}")

        rtts = []
        for _ in range(5):
            t0 = time.monotonic()
            ws.send_json({"type": "ping"})
            _, _, pg = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "pong", timeout=3.0)
            if pg is not None:
                rtts.append((time.monotonic() - t0) * 1000.0)
        rec("wss_ping_pong_rtt", len(rtts) == 5, f"{len(rtts)}/5 pongs, avg={round(sum(rtts)/max(1,len(rtts)), 2)} ms")

        ws.send_json({"type": "mode", "tier": "deck"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "mode_ack" and v.get("tier") == "deck", timeout=3.0)
        time.sleep(0.3)
        _, dbins, _ = e2e.drain_until(ws, lambda k, v: False, timeout=1.0)
        deck_vpkts = sum(1 for b in dbins if b and b[0] in (0x03, 0x04))
        rec("wss_deck_zero_video", deck_vpkts == 0, f"video_pkts={deck_vpkts}")

        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 960, "codec": "h264"})
        _, vbins, cfg = e2e.drain_until(ws, lambda k, v: k == "bin" and len(v) > 7 and v[0] == 0x03, timeout=6.0)
        cs = cfg[7:7 + cfg[6]].decode("utf-8", errors="replace") if isinstance(cfg, bytes) else ""
        rec("wss_video_h264", cs.startswith("avc1."), f"codec={cs}")

        # Voice dictation over WSS into focused TextEdit
        prev_app = e2e.osascript('tell application "System Events" to get name of first application process whose frontmost is true')
        e2e.osascript('tell application "TextEdit"\nactivate\nmake new document with properties {text:""}\nend tell')
        time.sleep(0.8)
        ws.send_json({"type": "voice_mode", "mode": "dictate"})
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)
        tr, res = e2e.stream_voice_and_wait(ws, "Wireless Tailscale dictation verified", timeout=45.0)
        time.sleep(0.5)
        txt = e2e.osascript('tell application "TextEdit" to get text of front document')
        ok_v = bool((tr or {}).get("text")) and (res or {}).get("tier") == "Dictate" and (
            "tailscale" in txt.lower() or "tail scale" in txt.lower()
        ) and "verified" in txt.lower()
        rec("wss_voice_dictation", ok_v, f"sttMs={round((tr or {}).get('sttMs', 0), 1)}, textbox={txt!r}")

        ws.send_json({"type": "voice_mode", "mode": "dictate"})
        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 1280})
    finally:
        ws.close()
        try:
            e2e.osascript('tell application "TextEdit" to close front document saving no')
        except Exception:
            pass
        if prev_app and prev_app != "TextEdit":
            try:
                e2e.activate_app(prev_app)
            except Exception:
                pass
        subprocess.run(["pbcopy"], input=orig_clip, text=True, timeout=5)

    # 4. VNC port 5900 reachable on Tailscale IP & Android app alive with 0 SSL/crash errors
    vnc_rc = subprocess.run(["nc", "-zv", "-w", "2", TS_IP, "5900"], capture_output=True, text=True).returncode
    rec("tailscale_vnc_5900_open", vnc_rc == 0, f"{TS_IP}:5900")

    pid = subprocess.run(_adb("shell", "pidof", "dev.glide.remote"), capture_output=True, text=True).stdout.strip()
    lc = subprocess.run(_adb("logcat", "-d", "--pid", pid or "0"), capture_output=True, text=True).stdout if pid else ""
    has_bad = any(x in lc for x in ("FATAL EXCEPTION", "ANR in dev.glide.remote", "SSL handshake", "ERR_CERT"))
    rec("android_wireless_app_healthy", bool(pid) and not has_bad, f"pid={pid}, ssl_or_crash={has_bad}")

    # Verify phone VNC intent works over Tailscale DNS
    vnc_res = subprocess.run(
        _adb("shell", "cmd", "package", "resolve-activity", "--brief", "-a", "android.intent.action.VIEW", "-d", f"vnc://{TS_HOST}:5900"),
        capture_output=True, text=True,
    ).stdout
    rec("android_vnc_dns_intent", "com.gaurav.avnc" in vnc_res, vnc_res.strip().splitlines()[-1] if vnc_res.strip() else "")

    # 5. Closed-loop visual UI check via CDP WebView harness (catches "Reconnecting..." stuck loops!)
    try:
        import glide_ui_harness as ui
        h = ui.GlideUIHarness()
        try:
            st_ui = h.state()
            on_ts = TS_HOST in (st_ui.get("url") or "")
            not_stuck = not st_ui.get("reconnecting") and (
                st_ui.get("visibleView") == "pair" or st_ui.get("connDot") == "ok"
            )
            detail = (
                f"url={st_ui.get('url')}, view={st_ui.get('visibleView')}, "
                f"dot={st_ui.get('connDot')}, title={st_ui.get('metaTitle')!r}, "
                f"hasFrame={st_ui.get('hasFrame')}"
            )
            rec("android_ui_not_reconnecting", on_ts and not_stuck, detail)
        finally:
            h.close()
    except Exception as exc:
        rec("android_ui_not_reconnecting", False, f"cdp_error={exc}")

    all_ok = all(t["ok"] for t in tests)
    report = {"timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "ok": all_ok, "tests": tests}
    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    REPORT_PATH.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"\nTailscale Wireless Summary: {sum(t['ok'] for t in tests)}/{len(tests)} passed -> {REPORT_PATH}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
