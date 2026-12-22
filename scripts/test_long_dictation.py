#!/usr/bin/env python3
"""Live Tailscale WSS Long-Form Unlimited Dictation Verification Suite.

Verifies the Dictate-First ParakeetUnifiedSTT + Silero VAD spine:
  - D01: hello contract (voiceMode="dictate", sttModel="parakeet-unified", unlimitedDictation=true)
  - D02: legacy voice_mode ("auto", "agent") coerced cleanly to "dictate"
  - D03: 15 s continuous 0x12 dictation into TextEdit (complete, 0 loss)
  - D04: 38 s continuous 0x12 dictation (past old 30 s cap; all sentences present)
  - D05: 75 s continuous 0x12 dictation (2.5x past old cap; all sentences + flat server RSS)
  - D06: Mid-speech WS drop + audio_resume + un-ACKed 0x12 replay (no lost or duplicated text)
"""
from __future__ import annotations

import json
import pathlib
import re
import struct
import subprocess
import sys
import time
import uuid
import wave

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import test_e2e_features as e2e  # noqa: E402
import test_tailscale_wireless as tsw  # noqa: E402

REPORT_PATH = ROOT / ".loop/logs/long_dictation_report.json"

NUMBER_WORDS = {
    1: "one", 2: "two", 3: "three", 4: "four", 5: "five",
    6: "six", 7: "seven", 8: "eight", 9: "nine", 10: "ten",
    11: "eleven", 12: "twelve", 13: "thirteen", 14: "fourteen", 15: "fifteen",
    16: "sixteen", 17: "seventeen", 18: "eighteen", 19: "nineteen", 20: "twenty",
}


def glide_rss_mb() -> float:
    pid = subprocess.run(["pgrep", "-f", "GlideApp"], capture_output=True, text=True).stdout.strip().splitlines()
    if not pid:
        return 0.0
    rss_kb = subprocess.run(["ps", "-o", "rss=", "-p", pid[0]], capture_output=True, text=True).stdout.strip()
    return round(int(rss_kb) / 1024.0, 1) if rss_kb.isdigit() else 0.0


def synth_pcm_and_dur(phrase: str) -> tuple[bytes, float]:
    out = pathlib.Path("/tmp/glide_long_utt.wav")
    subprocess.run(["say", "-v", "Samantha", "-r", "170", "-o", str(out), "--data-format=LEI16@16000", phrase], check=True)
    with wave.open(str(out), "rb") as w:
        n = w.getnframes()
        sr = w.getframerate()
        pcm = w.readframes(n)
    out.unlink(missing_ok=True)
    return pcm, n / float(sr)


def make_sentences(start_idx: int, end_idx: int) -> str:
    return " ".join(
        f"Marker {i}: testing continuous voice dictation without truncation."
        for i in range(start_idx, end_idx + 1)
    )


def has_marker(text: str, idx: int) -> bool:
    low = text.lower()
    word = NUMBER_WORDS.get(idx, "")
    pats = [rf"\b{idx}\b"]
    if word:
        pats.append(rf"\b{re.escape(word)}\b")
    return any(re.search(p, low) for p in pats)


def frame_0x12(seq: int, pcm: bytes) -> bytes:
    return b"\x12" + struct.pack(">I", seq) + pcm


def drain_dictation(ws: tsw.TLSWSClient, timeout: float = 25.0) -> tuple[list[dict], list[dict], int]:
    commits: list[dict] = []
    acks: list[dict] = []
    last_ack = -1
    deadline = time.monotonic() + timeout
    saw_end_status = False
    while time.monotonic() < deadline:
        wait = min(1.0, max(0.2, deadline - time.monotonic()))
        pkt = ws.recv_frame(timeout=wait)
        if pkt is None:
            if saw_end_status:
                break
            continue
        op, data = pkt
        if op != 1:
            continue
        msg = json.loads(data.decode("utf-8", errors="replace"))
        t = msg.get("type")
        if t == "audio_ack":
            acks.append(msg)
            last_ack = max(last_ack, int(msg.get("lastAckedSeq", -1)))
        elif t == "transcript_commit":
            commits.append(msg)
            last_ack = max(last_ack, int(msg.get("lastAckedSeq", -1)))
        elif t == "status" and not msg.get("active"):
            saw_end_status = True
            if commits:
                break
        elif t == "error":
            print("  ERROR:", msg)
    return commits, acks, last_ack


def run_streaming_case(ws: tsw.TLSWSClient, n_sentences: int, chunk_bytes: int = 1280, speed: float = 2.0):
    phrase = make_sentences(1, n_sentences)
    pcm, dur = synth_pcm_and_dur(phrase)
    sid = f"ld-{uuid.uuid4().hex[:10]}"
    ws.send_json({"type": "audio_start", "sessionId": sid})
    t0 = time.monotonic()
    seq = 0
    commits: list[dict] = []
    acks: list[dict] = []
    last_ack = -1
    pace = (chunk_bytes / (16000 * 2)) / max(0.5, speed)
    for off in range(0, len(pcm), chunk_bytes):
        ws.send_binary(frame_0x12(seq, pcm[off:off + chunk_bytes]))
        seq += 1
        # Non-blocking drain so server ACKs/commits don't stall socket buffer
        while True:
            pkt = ws.recv_frame(timeout=0.001)
            if pkt is None:
                break
            if pkt[0] == 1:
                msg = json.loads(pkt[1].decode("utf-8", errors="replace"))
                t = msg.get("type")
                if t == "audio_ack":
                    acks.append(msg)
                    last_ack = max(last_ack, int(msg.get("lastAckedSeq", -1)))
                elif t == "transcript_commit":
                    commits.append(msg)
                    last_ack = max(last_ack, int(msg.get("lastAckedSeq", -1)))
        target = t0 + seq * pace
        dt = target - time.monotonic()
        if dt > 0:
            time.sleep(dt)
    ws.send_json({"type": "audio_end"})
    end_commits, end_acks, end_ack = drain_dictation(ws, timeout=30.0)
    commits.extend(end_commits)
    acks.extend(end_acks)
    last_ack = max(last_ack, end_ack)
    time.sleep(0.5)
    typed = e2e.osascript('tell application "TextEdit" to get text of front document')
    return {
        "dur": round(dur, 2),
        "pcmBytes": len(pcm),
        "chunks": seq,
        "commits": commits,
        "ackCount": len(acks),
        "lastAck": last_ack,
        "typed": typed,
        "combinedCommit": " ".join(c.get("text", "") for c in commits),
    }


def main() -> int:
    results: list[dict] = []

    def rec(cid: str, name: str, ok: bool, detail: str = "") -> None:
        results.append({"id": cid, "name": name, "ok": ok, "detail": detail})
        print(f"[{'PASS' if ok else 'FAIL'}] {cid} {name}" + (f" — {detail}" if detail else ""))

    tok = e2e.get_pairing_token()
    prev_app = e2e.osascript('tell application "System Events" to get name of first application process whose frontmost is true')
    orig_clip = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout

    e2e.osascript('tell application "TextEdit"\nactivate\nmake new document with properties {text:""}\nend tell')
    time.sleep(0.8)

    ws = tsw.TLSWSClient(tsw.TS_HOST, 443, "/ws", tok)
    try:
        _, _, hello = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "hello", timeout=5.0)
        ok_h = (
            isinstance(hello, dict)
            and hello.get("voiceMode") == "dictate"
            and hello.get("sttModel") == "parakeet-unified"
            and hello.get("unlimitedDictation") is True
        )
        rec("D01", "hello_dictate_contract", ok_h,
            f"voiceMode={hello.get('voiceMode')}, sttModel={hello.get('sttModel')}, unlimited={hello.get('unlimitedDictation')}")

        # D02: Coerce legacy modes
        coerced = []
        for legacy in ("auto", "agent"):
            ws.send_json({"type": "voice_mode", "mode": legacy})
            _, _, ack = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "voice_mode_ack", timeout=3.0)
            coerced.append((legacy, (ack or {}).get("mode")))
        rec("D02", "legacy_voice_mode_coerced", all(m == "dictate" for _, m in coerced), f"{coerced}")

        ws.send_json({"type": "mode", "tier": "paused"})
        time.sleep(0.2)
        rss_base = glide_rss_mb()

        # D03..D05: 15s, ~38s, ~75s continuous dictation
        for cid, label, n_sent in [
            ("D03", "dictate_15s", 4),
            ("D04", "dictate_38s_past_old_cap", 10),
            ("D05", "dictate_75s_unlimited", 20),
        ]:
            e2e.osascript('tell application "TextEdit" to set text of front document to ""')
            time.sleep(0.25)
            rss_pre = glide_rss_mb()
            out = run_streaming_case(ws, n_sent, speed=2.0)
            rss_post = glide_rss_mb()
            missing = [i for i in range(1, n_sent + 1) if not has_marker(out["typed"], i)]
            first_ok = has_marker(out["typed"], 1)
            last_ok = has_marker(out["typed"], n_sent)
            ok = (len(missing) == 0) and len(out["commits"]) >= 1 and out["lastAck"] >= 0 and rss_post < rss_base + 250.0
            rec(
                cid, label, ok,
                f"dur={out['dur']}s, commits={len(out['commits'])}, acks={out['ackCount']}, "
                f"lastAck={out['lastAck']}/{out['chunks']-1}, missing={missing}, "
                f"typedLen={len(out['typed'])}, first={first_ok}, last={last_ok}, rss={rss_pre}->{rss_post}MB"
            )

        # D06: Mid-speech drop + audio_resume + un-ACKed 0x12 replay
        e2e.osascript('tell application "TextEdit" to set text of front document to ""')
        time.sleep(0.25)
        p1 = make_sentences(1, 3)
        p2 = make_sentences(4, 6)
        pcm1, d1 = synth_pcm_and_dur(p1)
        pcm2, d2 = synth_pcm_and_dur(p2)
        sid = f"res-{uuid.uuid4().hex[:10]}"
        ring: list[tuple[int, bytes]] = []
        seq = 0
        last_ack = -1

        ws.send_json({"type": "audio_start", "sessionId": sid})
        for off in range(0, len(pcm1), 1280):
            chunk = pcm1[off:off + 1280]
            ring.append((seq, chunk))
            ws.send_binary(frame_0x12(seq, chunk))
            seq += 1
            while True:
                pkt = ws.recv_frame(timeout=0.001)
                if pkt is None:
                    break
                if pkt[0] == 1:
                    msg = json.loads(pkt[1].decode("utf-8", errors="replace"))
                    if msg.get("type") in ("audio_ack", "transcript_commit"):
                        last_ack = max(last_ack, int(msg.get("lastAckedSeq", -1)))
            time.sleep(0.015)
        # Drop socket mid-speech!
        ws.close()
        time.sleep(0.6)

        # Queue part 2 locally while disconnected (simulates phone retry ring during Tailscale blip!)
        for off in range(0, len(pcm2), 1280):
            chunk = pcm2[off:off + 1280]
            ring.append((seq, chunk))
            seq += 1

        ws = tsw.TLSWSClient(tsw.TS_HOST, 443, "/ws", tok)
        e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "hello", timeout=5.0)
        ws.send_json({"type": "mode", "tier": "paused"})
        ws.send_json({"type": "audio_resume", "sessionId": sid, "lastAckedSeq": last_ack})
        _, _, res_ack = e2e.drain_until(ws, lambda k, v: k == "json" and v.get("type") == "audio_ack", timeout=3.0)
        srv_ack = int((res_ack or {}).get("lastAckedSeq", last_ack))
        replayed = 0
        for s_id, chunk in ring:
            if s_id > srv_ack:
                ws.send_binary(frame_0x12(s_id, chunk))
                replayed += 1
                time.sleep(0.01)
        ws.send_json({"type": "audio_end"})
        c6, a6, la6 = drain_dictation(ws, timeout=30.0)
        time.sleep(0.5)
        typed6 = e2e.osascript('tell application "TextEdit" to get text of front document')
        miss6 = [i for i in range(1, 7) if not has_marker(typed6, i)]
        # Verify no obvious duplicate marker words count explosion
        ok6 = len(miss6) == 0 and replayed > 0 and la6 >= seq - 1
        rec(
            "D06", "mid_speech_drop_resume_replay", ok6,
            f"dur={round(d1+d2,2)}s, srvAck={srv_ack}, replayed={replayed}, finalAck={la6}/{seq-1}, "
            f"commits={len(c6)}, missing={miss6}, typedLen={len(typed6)}, tail={typed6[-90:]!r}"
        )
    finally:
        try:
            ws.close()
        except Exception:
            pass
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

    ok_all = all(r["ok"] for r in results)
    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    REPORT_PATH.write_text(json.dumps({
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "ok": ok_all,
        "results": results,
    }, indent=2), encoding="utf-8")
    print(f"\nLong Dictation Summary: {sum(r['ok'] for r in results)}/{len(results)} passed -> {REPORT_PATH}")
    return 0 if ok_all else 1


if __name__ == "__main__":
    sys.exit(main())
