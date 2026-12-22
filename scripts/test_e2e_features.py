#!/usr/bin/env python3
"""End-to-End Automated Stage 2 Feature Test Suite (zero external deps).

Tests the live Glide Remote listener (127.0.0.1:7842) + connected Android device:
  1. HTTP static routes, manifest, PNG icons, auth rejection on /ws, authenticated hello
  2. Ping/pong, Tiles 0x01 JPEG mirroring, idle bandwidth, Video 0x03/0x04, hints & focus_state
  3. Clipboard round-trip + SecretScrubber redaction (restores original clipboard)
  4. Real Voice Transfer -> Mac FluidAudioSTT model -> Text -> Focused TextEdit text box:
       - Synthesizes real speech with macOS `say` -> 16 kHz mono Int16 PCM
       - Streams 0x10 binary frames over WebSocket (audio_start -> chunks -> audio_end)
       - Tests both voice_mode="dictate" and voice_mode="auto"
       - Empirically verifies model transcript AND text landed in the focused text box
  5. Direct input controls (type_text, key chord, move_delta) on the isolated test text box
  6. Connected Android device checks (adb, dev.glide.remote running, adb reverse, vnc:// -> AVNC, no crashes)

Usage:
  python3 scripts/test_e2e_features.py
  python3 scripts/test_e2e_features.py --skip-android
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import pathlib
import re
import socket
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import wave

ROOT = pathlib.Path(__file__).resolve().parent.parent
REPORT_PATH = ROOT / ".loop/logs/e2e_report.json"
HOST = "127.0.0.1"
PORT = 7842
BASE_URL = f"http://{HOST}:{PORT}"


class SimpleWSClient:
    """Minimal RFC 6455 client over stdlib socket for deterministic E2E testing."""

    def __init__(self, host: str, port: int, path: str, token: str):
        self.sock = socket.create_connection((host, port), timeout=10)
        self.sock.settimeout(8.0)
        self.buf = bytearray()
        ws_key = base64.b64encode(os.urandom(16)).decode("ascii")
        expected_accept = base64.b64encode(
            hashlib.sha1((ws_key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
        ).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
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
                raise ConnectionError("EOF during WS handshake")
            head += chunk
        hdr_bytes, rest = head.split(b"\r\n\r\n", 1)
        hdr_text = hdr_bytes.decode("latin1")
        if "101" not in hdr_text.splitlines()[0]:
            raise ConnectionError(f"WS upgrade failed: {hdr_text.splitlines()[0]}")
        if expected_accept not in hdr_text:
            raise ConnectionError("Invalid Sec-WebSocket-Accept header")
        self.buf.extend(rest)

    def _send_frame(self, opcode: int, payload: bytes) -> None:
        mask = os.urandom(4)
        hdr = bytearray([0x80 | opcode])
        n = len(payload)
        if n < 126:
            hdr.append(0x80 | n)
        elif n < 65536:
            hdr.append(0x80 | 126)
            hdr.extend(struct.pack("!H", n))
        else:
            hdr.append(0x80 | 127)
            hdr.extend(struct.pack("!Q", n))
        hdr.extend(mask)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        self.sock.sendall(bytes(hdr) + masked)

    def send_json(self, obj: dict) -> None:
        self._send_frame(0x1, json.dumps(obj).encode("utf-8"))

    def send_binary(self, data: bytes) -> None:
        self._send_frame(0x2, data)

    def recv_frame(self, timeout: float = 2.0) -> tuple[int, bytes] | None:
        deadline = time.monotonic() + timeout
        frag_opcode = None
        frag_buf = bytearray()
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                return None
            if len(self.buf) >= 2:
                b0, b1 = self.buf[0], self.buf[1]
                fin = (b0 & 0x80) != 0
                opcode = b0 & 0x0F
                masked = (b1 & 0x80) != 0
                length = b1 & 0x7F
                off = 2
                if length == 126:
                    if len(self.buf) < off + 2:
                        pass
                    else:
                        length = struct.unpack("!H", self.buf[off:off + 2])[0]
                        off += 2
                elif length == 127:
                    if len(self.buf) < off + 8:
                        pass
                    else:
                        length = struct.unpack("!Q", self.buf[off:off + 8])[0]
                        off += 8
                mask_len = 4 if masked else 0
                if (length < 126 or (length >= 126 and off > 2)) and len(self.buf) >= off + mask_len + length:
                    mask_key = self.buf[off:off + mask_len]
                    off += mask_len
                    payload = bytes(self.buf[off:off + length])
                    del self.buf[:off + length]
                    if masked:
                        payload = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
                    if opcode == 0x9:  # ping -> pong
                        self._send_frame(0xA, payload)
                        continue
                    if opcode == 0xA:  # pong
                        continue
                    if opcode == 0x8:  # close
                        return None
                    if opcode == 0x0:
                        frag_buf.extend(payload)
                        if fin:
                            return (frag_opcode or 0x2, bytes(frag_buf))
                        continue
                    if not fin:
                        frag_opcode = opcode
                        frag_buf = bytearray(payload)
                        continue
                    return (opcode, payload)
            self.sock.settimeout(max(0.05, min(0.5, rem)))
            try:
                chunk = self.sock.recv(65536)
                if not chunk:
                    return None
                self.buf.extend(chunk)
            except socket.timeout:
                continue

    def close(self) -> None:
        try:
            self._send_frame(0x8, b"")
        except Exception:
            pass
        try:
            self.sock.close()
        except Exception:
            pass


def http_get(path: str, headers: dict | None = None) -> tuple[int, str, bytes]:
    req = urllib.request.Request(BASE_URL + path, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status, r.headers.get("Content-Type", ""), r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.headers.get("Content-Type", ""), e.read()


def get_pairing_token() -> str:
    proc = subprocess.run(
        [str(pathlib.Path.home() / ".local/bin/glide"), "remote", "token"],
        capture_output=True, text=True, timeout=10,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"Failed to read pairing token: {proc.stderr.strip()}")
    # Extract the token value without ever printing it.
    for line in proc.stdout.splitlines():
        m = re.search(r"([A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4})", line.strip())
        if m:
            return m.group(1)
    tok = proc.stdout.strip().splitlines()[-1].strip().split()[-1]
    if not tok:
        raise RuntimeError("Empty pairing token")
    return tok


def synth_pcm16_16k(phrase: str) -> bytes:
    """Synthesizes real speech via macOS `say` and converts to 16 kHz mono signed Int16 LE PCM."""
    with tempfile.TemporaryDirectory() as td:
        aiff = pathlib.Path(td) / "speech.aiff"
        wav = pathlib.Path(td) / "speech16k.wav"
        subprocess.run(["say", "-v", "Samantha", "-r", "165", "-o", str(aiff), phrase], check=True, timeout=20)
        subprocess.run(
            ["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", str(aiff), str(wav)],
            check=True, timeout=20,
        )
        with wave.open(str(wav), "rb") as wf:
            assert wf.getframerate() == 16000 and wf.getnchannels() == 1 and wf.getsampwidth() == 2
            frames = wf.readframes(wf.getnframes())
    # Pad with 0.35s leading/trailing silence for clean endpointing in FluidAudioSTT.
    silence = b"\x00" * (16000 * 2 * 35 // 100)
    return silence + frames + silence


TS_IP = os.environ.get("GLIDE_TS_IP", "100.x.x.x")
ANDROID_SERIAL = os.environ.get("ANDROID_SERIAL", "")


def _adb_cmd(*args: str) -> list[str]:
    return ["adb", *(["-s", ANDROID_SERIAL] if ANDROID_SERIAL else []), *args]


def osascript(script: str, args: list[str] | None = None) -> str:
    cmd = ["osascript", "-e", script]
    if args:
        cmd.append("--")
        cmd.extend(args)
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
    if proc.returncode != 0:
        raise RuntimeError(f"osascript failed: {proc.stderr.strip()}")
    return proc.stdout.strip()


def activate_app(app_name: str) -> str:
    return osascript("on run argv\ntell application (item 1 of argv) to activate\nend run", [app_name])


def drain_until(ws: SimpleWSClient, predicate, timeout: float = 15.0) -> tuple[list[dict], list[bytes], dict | bytes | None]:
    texts: list[dict] = []
    bins: list[bytes] = []
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        res = ws.recv_frame(timeout=max(0.1, deadline - time.monotonic()))
        if res is None:
            continue
        opcode, payload = res
        if opcode == 0x1:
            try:
                obj = json.loads(payload.decode("utf-8"))
            except Exception:
                continue
            texts.append(obj)
            if predicate("json", obj):
                return texts, bins, obj
        elif opcode == 0x2:
            bins.append(payload)
            if predicate("bin", payload):
                return texts, bins, payload
    return texts, bins, None


def stream_voice_and_wait(ws: SimpleWSClient, phrase: str, timeout: float = 45.0) -> tuple[dict | None, dict | None]:
    pcm = synth_pcm16_16k(phrase)
    ws.send_json({"type": "audio_start"})
    # Realistic 100 ms chunks (3200 bytes @ 16 kHz Int16 mono)
    chunk_bytes = 3200
    for off in range(0, len(pcm), chunk_bytes):
        ws.send_binary(b"\x10" + pcm[off:off + chunk_bytes])
        time.sleep(0.01)
    ws.send_json({"type": "audio_end"})

    transcript = None
    result = None
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline and (transcript is None or result is None):
        res = ws.recv_frame(timeout=max(0.1, deadline - time.monotonic()))
        if res is None:
            continue
        op, payload = res
        if op != 0x1:
            continue
        try:
            msg = json.loads(payload.decode("utf-8"))
        except Exception:
            continue
        if msg.get("type") == "transcript":
            transcript = msg
        elif msg.get("type") == "result":
            result = msg
        elif msg.get("type") == "error":
            result = msg
            break
    return transcript, result


def record(results: dict, name: str, ok: bool, detail: str = "") -> None:
    results["tests"].append({"name": name, "ok": ok, "detail": detail})
    tag = "PASS" if ok else "FAIL"
    print(f"[{tag}] {name}" + (f" — {detail}" if detail else ""))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--skip-android", action="store_true")
    args = parser.parse_args()

    results = {"timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "ok": False, "tests": []}
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    prev_app = ""
    doc_opened = False
    ws: SimpleWSClient | None = None

    try:
        # 1. HTTP + Auth gates
        st, _, body = http_get("/healthz")
        record(results, "http_healthz", st == 200 and json.loads(body).get("ok") is True, f"status={st}")

        st, _, body = http_get("/")
        html = body.decode("utf-8")
        record(
            results, "http_pwa_shell",
            st == 200 and "Glide Remote" in html and "AudioWorkletNode" in html and "window.glidePTT" in html,
            f"status={st}, bytes={len(body)}",
        )

        st, _, body = http_get("/manifest.webmanifest")
        man = json.loads(body.decode("utf-8"))
        sizes = {i.get("sizes") for i in man.get("icons", [])}
        record(results, "http_manifest_icons", st == 200 and {"192x192", "512x512"}.issubset(sizes), f"sizes={sorted(sizes)}")

        for sz in (192, 512):
            st, ct, body = http_get(f"/icon-{sz}.png")
            dims = struct.unpack(">II", body[16:24]) if len(body) >= 24 and body[:8] == b"\x89PNG\r\n\x1a\n" else None
            record(results, f"http_icon_{sz}", st == 200 and "image/png" in ct and dims == (sz, sz), f"dims={dims}")

        st, _, _ = http_get("/ws", headers={
            "Upgrade": "websocket",
            "Connection": "Upgrade",
            "Sec-WebSocket-Key": base64.b64encode(os.urandom(16)).decode(),
            "Sec-WebSocket-Version": "13",
        })
        record(results, "ws_rejects_unauth", st in (401, 403, 429), f"status={st}")

        token = get_pairing_token()
        ws = SimpleWSClient(HOST, PORT, "/ws", token)

        # Wait for hello
        _, _, hello = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "hello", timeout=5.0)
        record(
            results, "ws_authenticated_hello",
            isinstance(hello, dict) and "tier" in hello and "voiceMode" in hello and "bounds" in hello,
            f"sttModel={hello.get('sttModel') if isinstance(hello, dict) else None}, "
            f"voiceMode={hello.get('voiceMode') if isinstance(hello, dict) else None}",
        )

        # 2. Ping / Pong
        ws.send_json({"type": "ping"})
        _, _, pong = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "pong", timeout=3.0)
        record(results, "ws_ping_pong", pong is not None)

        # 3. Mirroring modes (Tiles 0x01 JPEG, Video 0x03/0x04) + elements/focus_state
        ws.send_json({"type": "mode", "tier": "tiles", "maxWidth": 960})
        ws.send_json({"type": "keyframe"})
        _, _, kf_pkt = drain_until(ws, lambda k, v: k == "bin" and len(v) > 9 and v[0] == 0x01, timeout=6.0)
        if isinstance(kf_pkt, bytes):
            w, h = struct.unpack("!HH", kf_pkt[1:5])
            is_jpeg = kf_pkt[7:9] == b"\xff\xd8"
            record(results, "mirror_tiles_full_jpeg", is_jpeg and w > 0 and h > 0, f"{w}x{h}, {len(kf_pkt)} B")
        else:
            record(results, "mirror_tiles_full_jpeg", False, "no 0x01 full JPEG received (check Screen Recording grant on Glide.app)")

        ws.send_json({"type": "hints", "enabled": True})
        ws.send_json({"type": "refresh_elements"})
        msgs, _, _ = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "focus_state", timeout=5.0)
        got_elements = any(m.get("type") == "elements" for m in msgs)
        got_focus = next((m for m in msgs if m.get("type") == "focus_state"), None)
        record(results, "mirror_elements_and_focus", got_elements and got_focus is not None,
               f"elements={got_elements}, app={got_focus.get('appName') if got_focus else None}")

        ws.send_json({"type": "mode", "tier": "video", "maxWidth": 960, "codec": "h264", "bitrate": 1200000})
        _, bins, cfg_pkt = drain_until(ws, lambda k, v: k == "bin" and len(v) > 7 and v[0] == 0x03, timeout=6.0)
        if isinstance(cfg_pkt, bytes):
            slen = cfg_pkt[6]
            codec_str = cfg_pkt[7:7 + slen].decode("utf-8", errors="replace")
            has_chunk = any(len(b) > 6 and b[0] == 0x04 for b in bins)
            if not has_chunk:
                _, _, chunk_pkt = drain_until(ws, lambda k, v: k == "bin" and len(v) > 6 and v[0] == 0x04, timeout=4.0)
                has_chunk = chunk_pkt is not None
            record(results, "mirror_video_h264", codec_str.startswith("avc1.") and has_chunk, f"codec={codec_str}, keyframe={has_chunk}")
        else:
            record(results, "mirror_video_h264", False, "no 0x03 videoConfig received")

        ws.send_json({"type": "mode", "tier": "tiles", "maxWidth": 960})

        # 4. Clipboard round-trip + SecretScrubber
        sentinel = "glide-e2e-clipboard-ok-42"
        ws.send_json({"type": "clipboard_set", "text": sentinel})
        drain_until(ws, lambda k, v: k == "json" and v.get("type") in ("status", "error"), timeout=3.0)
        ws.send_json({"type": "clipboard_get"})
        _, _, clip_msg = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "clipboard", timeout=3.0)
        record(
            results, "clipboard_roundtrip",
            isinstance(clip_msg, dict) and clip_msg.get("text") == sentinel and clip_msg.get("redacted") is False,
            f"redacted={clip_msg.get('redacted') if isinstance(clip_msg, dict) else None}",
        )

        fake_secret = "sk-proj-9876543210abcdef123456"
        ws.send_json({"type": "clipboard_set", "text": f"key={fake_secret}"})
        drain_until(ws, lambda k, v: k == "json" and v.get("type") in ("status", "error"), timeout=3.0)
        ws.send_json({"type": "clipboard_get"})
        _, _, scrub_msg = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "clipboard", timeout=3.0)
        scrub_text = scrub_msg.get("text", "") if isinstance(scrub_msg, dict) else ""
        record(
            results, "clipboard_secret_scrubber",
            isinstance(scrub_msg, dict) and scrub_msg.get("redacted") is True and "[REDACTED]" in scrub_text and fake_secret not in scrub_text,
            f"redacted={scrub_msg.get('redacted') if isinstance(scrub_msg, dict) else None}",
        )

        # 5. REAL End-to-End Voice Transfer -> Mac FluidAudioSTT -> Text -> Focused TextEdit Box
        try:
            prev_app = osascript('tell application "System Events" to get name of first application process whose frontmost is true')
        except Exception:
            prev_app = ""

        osascript('''
tell application "TextEdit"
    activate
    make new document with properties {text:""}
end tell
''')
        doc_opened = True
        time.sleep(1.0)
        # Ensure focus_state sees TextEdit editable non-secure field (ignore stale pre-document events)
        te_focus = None
        for _ in range(4):
            ws.send_json({"type": "refresh_elements"})
            msgs, _, hit = drain_until(
                ws,
                lambda k, v: k == "json" and v.get("type") == "focus_state" and v.get("appName") == "TextEdit" and v.get("isEditable") is True,
                timeout=2.0,
            )
            if isinstance(hit, dict):
                te_focus = hit
                break
            te_focus = next((m for m in reversed(msgs) if m.get("type") == "focus_state"), te_focus)
            time.sleep(0.4)
        record(
            results, "focus_state_detects_textedit",
            isinstance(te_focus, dict) and te_focus.get("isEditable") is True and te_focus.get("isSecure") is False,
            f"app={te_focus.get('appName') if te_focus else None}, role={te_focus.get('role') if te_focus else None}, "
            f"isEditable={te_focus.get('isEditable') if te_focus else None}, isSecure={te_focus.get('isSecure') if te_focus else None}",
        )

        def read_textedit_text() -> str:
            try:
                return osascript('tell application "TextEdit" to get text of front document')
            except Exception:
                return ""

        def frontmost_app() -> str:
            try:
                return osascript('tell application "System Events" to get name of first application process whose frontmost is true')
            except Exception:
                return ""

        def ensure_textedit_front() -> None:
            if frontmost_app() != "TextEdit":
                osascript('tell application "TextEdit" to activate')
                time.sleep(0.3)

        # Phase A: Explicit dictate mode
        ensure_textedit_front()
        ws.send_json({"type": "voice_mode", "mode": "dictate"})
        drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)

        phrase_a = "Hello from Android Glide voice dictation test"
        tr_a, res_a = stream_voice_and_wait(ws, phrase_a, timeout=45.0)
        time.sleep(0.6)
        doc_text_a = read_textedit_text()
        tr_a_text = (tr_a or {}).get("text", "")
        tr_a_ms = (tr_a or {}).get("sttMs", 0)
        ok_a = (
            bool(tr_a_text)
            and (res_a or {}).get("tier") == "Dictate"
            and (res_a or {}).get("ok") is True
            and any(w in doc_text_a.lower() for w in ("hello", "android", "glide", "dictation"))
        )
        record(
            results, "voice_dictate_to_focused_textbox",
            ok_a,
            f"sttMs={round(tr_a_ms, 1)}, transcript={tr_a_text!r}, textbox={doc_text_a!r}, res_tier={(res_a or {}).get('tier')}, front={frontmost_app()}",
        )

        # Phase B: Auto mode (detects editable non-secure field automatically)
        ensure_textedit_front()
        ws.send_json({"type": "voice_mode", "mode": "auto"})
        drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)
        phrase_b = "Second automatic check"
        tr_b, res_b = stream_voice_and_wait(ws, phrase_b, timeout=45.0)
        time.sleep(0.6)
        doc_text_b = read_textedit_text()
        tr_b_text = (tr_b or {}).get("text", "")
        ok_b = (
            bool(tr_b_text)
            and (res_b or {}).get("tier") == "Dictate"
            and (res_b or {}).get("ok") is True
            and len(doc_text_b) > len(doc_text_a)
            and any(w in doc_text_b.lower() for w in ("second", "automatic", "check"))
        )
        record(
            results, "voice_auto_to_focused_textbox",
            ok_b,
            f"sttMs={round((tr_b or {}).get('sttMs', 0), 1)}, transcript={tr_b_text!r}, textbox={doc_text_b!r}, res_tier={(res_b or {}).get('tier')}, front={frontmost_app()}",
        )

        # Phase B2: Spoken "delete that" command erases previous dictated chunk
        ensure_textedit_front()
        ws.send_json({"type": "voice_mode", "mode": "dictate"})
        drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)
        tr_del, res_del = stream_voice_and_wait(ws, "delete that", timeout=45.0)
        time.sleep(0.6)
        doc_text_del = read_textedit_text()
        record(
            results, "voice_delete_that_erase",
            (res_del or {}).get("ok") is True and len(doc_text_del) < len(doc_text_b),
            f"transcript={(tr_del or {}).get('text')!r}, before_len={len(doc_text_b)}, after_len={len(doc_text_del)}, summary={(res_del or {}).get('summary')!r}",
        )

        # Phase C: Direct input controls (type_text, special chars, key, move_delta)
        ensure_textedit_front()
        marker = " [direct-ok]"
        ws.send_json({"type": "type_text", "text": marker})
        _, _, type_res = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "result" and v.get("request") == "type_text", timeout=5.0)
        time.sleep(0.4)
        doc_text_c = read_textedit_text()
        record(results, "direct_type_text", marker in doc_text_c and (type_res or {}).get("ok") is True, f"tail={doc_text_c[-40:]!r}, front={frontmost_app()}")

        specials = " !@#$%^&*()_+-=[]{}|;':\",./<>?"
        ws.send_json({"type": "type_text", "text": specials})
        _, _, spec_res = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "result" and v.get("request") == "type_text", timeout=5.0)
        time.sleep(0.4)
        doc_text_sp = read_textedit_text()
        norm_sp = doc_text_sp.translate(str.maketrans({"’": "'", "‘": "'", "”": '"', "“": '"'}))
        record(results, "direct_type_special_chars", specials.strip() in norm_sp and (spec_res or {}).get("ok") is True, f"tail={doc_text_sp[-40:]!r}")

        ws.send_json({"type": "key", "chord": "return"})
        _, _, key_res = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "result" and str(v.get("request", "")).startswith("key "), timeout=5.0)
        record(results, "direct_key_chord", isinstance(key_res, dict) and key_res.get("ok") is True)

        ws.send_json({"type": "move_delta", "dx": 6, "dy": 0})
        ws.send_json({"type": "ping"})
        _, _, pong2 = drain_until(ws, lambda k, v: k == "json" and v.get("type") == "pong", timeout=3.0)
        record(results, "direct_move_delta", pong2 is not None)

        # Restore voice mode + tier
        ws.send_json({"type": "voice_mode", "mode": "auto"})
        ws.send_json({"type": "mode", "tier": "tiles", "maxWidth": 1280})

        # 6. Android device checks
        if not args.skip_android:
            devs = subprocess.run(_adb_cmd("devices"), capture_output=True, text=True, timeout=10).stdout
            has_dev = any(line.endswith("\tdevice") for line in devs.splitlines())
            rev = subprocess.run(_adb_cmd("reverse", "--list"), capture_output=True, text=True, timeout=10).stdout
            pid = subprocess.run(_adb_cmd("shell", "pidof", "dev.glide.remote"), capture_output=True, text=True, timeout=10).stdout.strip()
            vnc = subprocess.run(
                _adb_cmd("shell", "cmd", "package", "resolve-activity", "--brief", "-a", "android.intent.action.VIEW", "-d", f"vnc://{TS_IP}:5900"),
                capture_output=True, text=True, timeout=10,
            ).stdout
            logcat = subprocess.run(
                _adb_cmd("logcat", "-d", "--pid", pid or "0"),
                capture_output=True, text=True, timeout=10,
            ).stdout if pid else ""
            record(results, "android_device_connected", has_dev)
            record(results, "android_usb_reverse_7842", "tcp:7842" in rev, rev.strip().replace("\n", "; "))
            record(results, "android_app_running", bool(pid), f"pid={pid}")
            record(results, "android_vnc_resolves_avnc", "com.gaurav.avnc" in vnc, vnc.strip().splitlines()[-1] if vnc.strip() else "")
            record(results, "android_no_fatal_crash", "FATAL EXCEPTION" not in logcat)

    finally:
        if ws is not None:
            ws.close()
        if doc_opened:
            try:
                osascript('tell application "TextEdit" to close front document saving no')
            except Exception:
                pass
        if prev_app and prev_app != "TextEdit":
            try:
                activate_app(prev_app)
            except Exception:
                pass
        # Restore original clipboard
        subprocess.run(["pbcopy"], input=orig_clip, text=True, timeout=5)

    all_ok = all(t["ok"] for t in results["tests"])
    results["ok"] = all_ok
    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    REPORT_PATH.write_text(json.dumps(results, indent=2), encoding="utf-8")
    passed = sum(1 for t in results["tests"] if t["ok"])
    total = len(results["tests"])
    print(f"\nE2E Summary: {passed}/{total} passed -> {REPORT_PATH}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
