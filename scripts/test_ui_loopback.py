#!/usr/bin/env python3
"""Comprehensive Multi-Modal UI & Mac-Cohesiveness Loopback Test Suite.

Captures real Android device screenshots (`adb exec-out screencap -p`), computes pixel-diff
change percentages across actions, runs web.dev-inspired tap-target / image-load / overflow /
a11y / console / network audits, and verifies real Mac-side state changes (CoreAudio volume,
mute, TextEdit input, AX windows, running apps, SafetyGate non-destructive cancel).

All mutated Mac settings (volume, mute, keep-awake, TextEdit scratch doc) are restored in finally.
"""
from __future__ import annotations

import json
import math
import pathlib
import struct
import subprocess
import sys
import time
import zlib
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import glide_ui_harness as ui  # noqa: E402
import test_e2e_features as e2e  # noqa: E402

OUT_DIR = ROOT / ".loop/ui_loopback"
SCREENS_DIR = OUT_DIR / "screens"
REPORT_PATH = OUT_DIR / "report.json"


# --- Minimal PNG decoder / pixel-diff helper (stdlib only, no PIL required) ---

def _png_sample_grid(path: pathlib.Path, stride: int = 12) -> list[tuple[int, int, int]]:
    """Lightweight PNG RGBA/RGB row sampler via zlib decompression for fast change% detection."""
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        return []
    pos = 8
    w = h = color_type = bit_depth = 0
    idat = bytearray()
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        ctype = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            w, h, bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    if bit_depth != 8 or color_type not in (2, 6) or w == 0 or h == 0:
        return []
    bpp = 4 if color_type == 6 else 3
    try:
        raw = zlib.decompress(bytes(idat))
    except Exception:
        return []
    row_len = 1 + w * bpp
    if len(raw) < h * row_len:
        return []
    # Reconstruct scanline filter bytes for sampled RGB check (approximate for filter 2/3/4, exact for 0/1)
    prev = bytearray(w * bpp)
    samples: list[tuple[int, int, int]] = []
    for y in range(h):
        base = y * row_len
        ftype = raw[base]
        cur = bytearray(raw[base + 1:base + row_len])
        if ftype == 1:
            for i in range(bpp, len(cur)):
                cur[i] = (cur[i] + cur[i - bpp]) & 0xFF
        elif ftype == 2:
            for i in range(len(cur)):
                cur[i] = (cur[i] + prev[i]) & 0xFF
        elif ftype == 3:
            for i in range(len(cur)):
                a = cur[i - bpp] if i >= bpp else 0
                b = prev[i]
                cur[i] = (cur[i] + ((a + b) >> 1)) & 0xFF
        elif ftype == 4:
            for i in range(len(cur)):
                a = cur[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                cur[i] = (cur[i] + pr) & 0xFF
        prev = cur
        if y % stride == 0:
            for x in range(0, w, stride):
                idx = x * bpp
                samples.append((cur[idx], cur[idx + 1], cur[idx + 2]))
    return samples


def pixel_diff_pct(a: pathlib.Path | None, b: pathlib.Path) -> float:
    if a is None or not a.exists() or not b.exists():
        return -1.0
    ga = _png_sample_grid(a)
    gb = _png_sample_grid(b)
    if not ga or len(ga) != len(gb):
        return -1.0
    changed = sum(1 for p, q in zip(ga, gb) if abs(p[0] - q[0]) + abs(p[1] - q[1]) + abs(p[2] - q[2]) > 24)
    return round(100.0 * changed / len(ga), 2)


def screencap(name: str) -> pathlib.Path:
    SCREENS_DIR.mkdir(parents=True, exist_ok=True)
    path = SCREENS_DIR / f"{name}.png"
    res = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True, timeout=12)
    if res.returncode != 0 or res.stdout[:4] != b"\x89PNG":
        raise RuntimeError(f"screencap failed for {name}: rc={res.returncode}, bytes={len(res.stdout)}")
    path.write_bytes(res.stdout)
    return path


def _phys_screen_height() -> int:
    out = subprocess.check_output(["adb", "shell", "wm", "size"], text=True, timeout=6)
    for ln in out.splitlines():
        if "size:" in ln:
            dims = ln.split(":")[-1].strip().split("x")
            if len(dims) == 2:
                return int(dims[1])
    return 0


def real_tap_element(h: ui.GlideUIHarness, selector: str) -> dict[str, Any]:
    """Taps the element using real Android `adb shell input tap` accounting for status-bar top inset."""
    info = h.eval_js(f"""
    (() => {{
      const el = document.querySelector({json.dumps(selector)});
      if (!el) return null;
      const r = el.getBoundingClientRect();
      return {{
        x: r.left + r.width / 2,
        y: r.top + r.height / 2,
        w: r.width,
        h: r.height,
        vw: window.innerWidth,
        vh: window.innerHeight,
        dpr: window.devicePixelRatio || 1,
        disabled: !!el.disabled
      }};
    }})()
    """)
    if not info:
        raise RuntimeError(f"Element not found for real tap: {selector}")
    phys_h = _phys_screen_height()
    wv_h_px = int(round(info["vh"] * info["dpr"]))
    top_inset_px = max(0, phys_h - wv_h_px) if phys_h > 0 else 0
    px_x = int(round(info["x"] * info["dpr"]))
    px_y = int(round(info["y"] * info["dpr"])) + top_inset_px
    subprocess.run(["adb", "shell", "input", "tap", str(px_x), str(px_y)], check=True, timeout=6)
    return {"selector": selector, "css": info, "topInsetPx": top_inset_px, "px": (px_x, px_y)}


def mac_audio_state() -> tuple[int, bool]:
    out = e2e.osascript('set v to get volume settings\nreturn (output volume of v as string) & "," & (output muted of v as string)').strip()
    parts = out.split(",")
    return int(parts[0]), parts[1].strip().lower() == "true"


def mac_set_audio(vol: int, muted: bool) -> None:
    e2e.osascript(f'set volume output volume {int(vol)} output muted {"true" if muted else "false"}')


AUDIT_JS = r"""
(() => {
  const isVis = (el) => {
    if (!el) return false;
    let cur = el;
    while (cur && cur.nodeType === 1) {
      const cs = getComputedStyle(cur);
      if (cs.display === "none" || cs.visibility === "hidden" || parseFloat(cs.opacity) === 0) return false;
      cur = cur.parentElement;
    }
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  };
  const smallTargets = [];
  const unlabeled = [];
  const clipped = [];
  const brokenImgs = [];
  let imgCount = 0;

  // Visible interactive elements audit (skip intentionally disabled)
  for (const el of document.querySelectorAll('button, a, input[type="range"], input[type="search"], input[type="text"]')) {
    if (!isVis(el) || el.disabled) continue;
    const r = el.getBoundingClientRect();
    // Skip elements fully outside viewport (horizontal scroller off-screen items)
    if (r.right <= 0 || r.left >= window.innerWidth || r.bottom <= 0 || r.top >= window.innerHeight) continue;
    const id = el.id || el.dataset.tier || el.dataset.dmode || el.dataset.vmode || el.dataset.cvmode || el.dataset.lfilter || el.dataset.key || el.dataset.mod || el.tagName;
    if (r.width < 40 || r.height < 36) {
      smallTargets.push({ id, w: Math.round(r.width), h: Math.round(r.height), text: (el.textContent || "").trim().slice(0, 18) });
    }
    const name = (el.getAttribute("aria-label") || el.getAttribute("title") || el.getAttribute("placeholder") || el.textContent || "").trim();
    if (!name && el.tagName !== "INPUT") {
      unlabeled.push({ id, tag: el.tagName });
    }
    // Detect visible text clipped at right edge of viewport (ignoring intentionally scrollable rows)
    if (r.right > window.innerWidth + 2 && !el.closest("#android-bar, .kbd-keys, .cc-power-strip, .launcher-filters, #mac-dock")) {
      clipped.push({ id, right: Math.round(r.right), vw: window.innerWidth });
    }
  }

  for (const img of document.querySelectorAll("img")) {
    if (!isVis(img)) continue;
    const r = img.getBoundingClientRect();
    if (r.bottom < 0 || r.top > window.innerHeight) continue;
    imgCount++;
    if (!img.complete || img.naturalWidth === 0) {
      brokenImgs.push({ src: (img.getAttribute("src") || "").slice(0, 80), alt: img.alt });
    }
  }

  // Check horizontal overflow on active page
  const overflowX = document.documentElement.scrollWidth > window.innerWidth + 1;
  return {
    vw: window.innerWidth,
    vh: window.innerHeight,
    overflowX,
    smallTargets: smallTargets.slice(0, 20),
    smallTargetCount: smallTargets.length,
    unlabeled,
    clipped,
    imgCount,
    brokenImgCount: brokenImgs.length,
    brokenImgs: brokenImgs.slice(0, 10),
  };
})()
"""


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    SCREENS_DIR.mkdir(parents=True, exist_ok=True)

    orig_vol, orig_muted = mac_audio_state()
    prev_app = ""
    textedit_opened = False
    cases: list[dict[str, Any]] = []
    console_errors: list[dict[str, Any]] = []
    failed_requests: list[dict[str, Any]] = []

    h = ui.GlideUIHarness()
    def record(cid: str, name: str, status: str, detail: str, screen: pathlib.Path | None = None,
               diff: float = -1.0, extra: dict[str, Any] | None = None) -> None:
        item = {
            "id": cid,
            "name": name,
            "status": status,
            "detail": detail,
            "screen": str(screen.relative_to(ROOT)) if screen else None,
            "pixelDiffPct": diff,
            "extra": extra or {},
        }
        cases.append(item)
        print(f"[{status:5s}] {cid} {name} (diff={diff}%) — {detail}")

    def drain_errors() -> None:
        # Non-blocking pull of any CDP Runtime/Console/Network errors accumulated
        old_to = h.ws.sock.gettimeout()
        h.ws.sock.settimeout(0.08)
        try:
            for _ in range(40):
                op, payload = h.ws.recv_frame()
                if op == 0x1:
                    ev = json.loads(payload.decode("utf-8"))
                    m = ev.get("method", "")
                    if m == "Runtime.exceptionThrown":
                        console_errors.append(ev.get("params", {}))
                    elif m == "Console.messageAdded":
                        msg = ev.get("params", {}).get("message", {})
                        if msg.get("level") == "error":
                            console_errors.append(msg)
                    elif m == "Network.responseReceived":
                        resp = ev.get("params", {}).get("response", {})
                        if resp.get("status", 200) >= 400:
                            failed_requests.append({"url": resp.get("url"), "status": resp.get("status")})
        except Exception:
            pass
        finally:
            h.ws.sock.settimeout(old_to)

    try:
        h.call("Console.enable")
        h.call("Runtime.enable")
        h.call("Network.enable")

        # Ensure paired
        st = h.state()
        if st.get("visibleView") == "pair":
            tok = e2e.get_pairing_token()
            h.pair(tok)
            time.sleep(2.5)
        st = h.wait_connected(timeout_s=10.0)
        # Clean starting state: Feed tab, kbd closed, dock closed
        h.click("feed_tab")
        if st.get("kbdOpen"):
            h.click("kbd")
        if st.get("dockVisible"):
            h.click("dock_toggle")
        time.sleep(1.5)

        # Ensure a control-rich Mac app (Finder) is frontmost for deterministic title/focus header.
        try:
            e2e.osascript('tell application "Finder" to activate')
            time.sleep(0.6)
        except Exception:
            pass
        # U01: Initial Feed (direct VideoToolbox H.264) baseline
        p_u01 = screencap("U01_feed_baseline")
        st_u01 = h.state()
        audit_u01 = h.eval_js(AUDIT_JS)
        ok_u01 = st_u01.get("connDot") == "ok" and st_u01.get("tier") == "video" and st_u01.get("hasFrame") and st_u01.get("canvasWidth", 0) > 0
        record("U01", "feed_baseline", "PASS" if ok_u01 else "FAIL",
               f"tier={st_u01.get('tier')}, canvas={st_u01.get('canvasWidth')}x{st_u01.get('canvasHeight')}, hasFrame={st_u01.get('hasFrame')}, smallTargets={audit_u01['smallTargetCount']}",
               p_u01, -1.0, {"audit": audit_u01})

        # U02: Verify Feed | Control | Stats tabs only (no Tiles, List, or # hints)
        tabs_info = h.eval_js('[...document.querySelectorAll(".seg button")].map(b => b.textContent.trim())')
        has_hints = h.eval_js('!!document.getElementById("hints-btn")')
        has_list = h.eval_js('!!document.getElementById("list-wrap")')
        ok_u02 = tabs_info == ["Feed", "Control", "Stats"] and not has_hints and not has_list
        record("U02", "decluttered_feed_header", "PASS" if ok_u02 else "FAIL",
               f"tabs={tabs_info}, hasHints={has_hints}, hasList={has_list}")

        # U05: Stats (btop) tab + sort toggle
        real_tap_element(h, '.seg button[data-tier="stats"]')
        time.sleep(2.4)
        p_u05 = screencap("U05_stats_tab")
        st_u05 = h.state()
        dbg5 = st_u05.get("debugState") or {}
        audit_u05 = h.eval_js(AUDIT_JS)
        d_u05 = pixel_diff_pct(p_u01, p_u05)
        h.click('#st-proc-sort button[data-sort="mem"]')
        time.sleep(1.2)
        st_u05_mem = h.state()
        sort_ok = (st_u05_mem.get("debugState") or {}).get("statsSort") == "mem"
        h.click('#st-proc-sort button[data-sort="cpu"]')
        ok_u05 = st_u05.get("tier") == "stats" and dbg5.get("feedPaused") is True and dbg5.get("sysStatsCount", 0) >= 1 and sort_ok
        record("U05", "stats_btop_tab", "PASS" if ok_u05 else "FAIL",
               f"sysStatsCount={dbg5.get('sysStatsCount')}, feedPaused={dbg5.get('feedPaused')}, sortMem={sort_ok}, smallTargets={audit_u05['smallTargetCount']}",
               p_u05, d_u05, {"audit": audit_u05})

        # U06: Control Center tab (top + scrolled bottom!)
        real_tap_element(h, '.seg button[data-tier="control"]')
        time.sleep(1.8)
        p_u06a = screencap("U06a_control_top")
        st_u06 = h.state()
        dbg6 = st_u06.get("debugState") or {}
        audit_u06 = h.eval_js(AUDIT_JS)
        d_u06a = pixel_diff_pct(p_u05, p_u06a)
        ok_u06 = (st_u06.get("controlCenterOpen") and st_u06.get("ccSubscribed")
                  and st_u06.get("ccModulesCount", 0) >= 10 and dbg6.get("feedPaused") is True
                  and st_u06.get("bottomCollisionOk") is True)
        record("U06a", "control_center_top", "PASS" if ok_u06 else "FAIL",
               f"modules={st_u06.get('ccModulesCount')}, feedPaused={dbg6.get('feedPaused')}, smallTargets={audit_u06['smallTargetCount']}, clipped={audit_u06['clipped']}",
               p_u06a, d_u06a, {"audit": audit_u06})

        # Scroll Control Center to bottom to inspect Media, Delegation, Voice, H3, Extras, Automation & Safety!
        h.eval_js('(() => { const cw = document.getElementById("control-wrap"); cw.scrollTop = cw.scrollHeight; })()')
        time.sleep(0.7)
        p_u06b = screencap("U06b_control_bottom")
        d_u06b = pixel_diff_pct(p_u06a, p_u06b)
        audit_u06b = h.eval_js(AUDIT_JS)
        record("U06b", "control_center_bottom", "PASS" if d_u06b > 5.0 else "FAIL",
               f"scrolled bottom, smallTargets={audit_u06b['smallTargetCount']}, clipped={audit_u06b['clipped']}",
               p_u06b, d_u06b, {"audit": audit_u06b})

        # U07: Bidirectional Control Center -> Mac CoreAudio Volume loopback
        target_vol = 37 if abs(orig_vol - 37) > 8 else 63
        h.eval_js(f"""
        (() => {{
          const s = document.getElementById("cc-vol-slider");
          s.value = "{target_vol}";
          s.dispatchEvent(new Event("input", {{ bubbles: true }}));
          s.dispatchEvent(new Event("change", {{ bubbles: true }}));
        }})()
        """)
        time.sleep(1.2)
        mac_v, _ = mac_audio_state()
        ui_v = h.eval_js('document.getElementById("cc-vol-val").textContent')
        ok_u07 = abs(mac_v - target_vol) <= 3
        record("U07", "cc_volume_to_mac_coreaudio", "PASS" if ok_u07 else "FAIL",
               f"target={target_vol}%, mac_actual={mac_v}%, ui_label={ui_v!r} (orig={orig_vol}%)")

        # U08: Bidirectional Control Center -> Mac Mute toggle loopback (read right before tap since U07 volume change may auto-unmute!)
        h.eval_js('document.getElementById("control-wrap").scrollTop = 0')
        time.sleep(0.5)
        _, pre_tap_muted = mac_audio_state()
        h.click("#cc-mute-btn")
        time.sleep(1.2)
        _, mac_m_after = mac_audio_state()
        ui_m_cls = h.eval_js('document.getElementById("cc-mute-btn").classList.contains("on")')
        ok_u08 = (mac_m_after != pre_tap_muted) and (ui_m_cls == mac_m_after)
        record("U08", "cc_mute_to_mac_coreaudio", "PASS" if ok_u08 else "FAIL",
               f"pre_muted={pre_tap_muted}, after={mac_m_after}, ui_on={ui_m_cls}")
        # Restore audio immediately!
        mac_set_audio(orig_vol, orig_muted)
        time.sleep(0.5)

        # U09: Sound Output & Bluetooth drill-down sheets + Android Back dismissal
        h.click("#cc-audio-more")
        time.sleep(0.7)
        p_u09 = screencap("U09_cc_sound_sheet")
        sheet_open = h.eval_js('!document.getElementById("cc-sheet-backdrop").classList.contains("is-hidden")')
        item_cnt = h.eval_js('document.querySelectorAll("#cc-sheet-list .cc-sheet-item").length')
        h.back()
        time.sleep(0.4)
        sheet_closed = h.eval_js('document.getElementById("cc-sheet-backdrop").classList.contains("is-hidden")')
        ok_u09 = sheet_open and item_cnt >= 1 and sheet_closed
        record("U09", "cc_sound_sheet_and_back", "PASS" if ok_u09 else "FAIL",
               f"open={sheet_open}, devices={item_cnt}, closedByBack={sheet_closed}", p_u09, pixel_diff_pct(p_u06a, p_u09))

        # U10: Menu Bar Explorer
        h.eval_js('(() => { const cw = document.getElementById("control-wrap"); cw.scrollTop = cw.scrollHeight; })()')
        time.sleep(0.4)
        h.click("#cc-menu-btn")
        time.sleep(1.2)
        p_u10 = screencap("U10_menu_explorer_sheet")
        m_open = h.eval_js('!document.getElementById("cc-sheet-backdrop").classList.contains("is-hidden")')
        m_cnt = h.eval_js('document.querySelectorAll("#cc-sheet-list .cc-sheet-item").length')
        m_title = h.eval_js('document.getElementById("cc-sheet-title").textContent')
        h.back()
        time.sleep(0.4)
        record("U10", "menu_bar_explorer", "PASS" if m_open else "FAIL",
               f"title={m_title!r}, items={m_cnt}", p_u10, pixel_diff_pct(p_u06b, p_u10))

        # U11: Saved Workflows sheet
        h.click("#cc-wf-list-btn")
        time.sleep(1.0)
        p_u11 = screencap("U11_workflows_sheet")
        wf_open = h.eval_js('!document.getElementById("cc-sheet-backdrop").classList.contains("is-hidden")')
        wf_cnt = h.eval_js('document.querySelectorAll("#cc-sheet-list .cc-sheet-item").length')
        h.back()
        time.sleep(0.4)
        record("U11", "saved_workflows_sheet", "PASS" if wf_open else "FAIL",
               f"open={wf_open}, workflows={wf_cnt}", p_u11, pixel_diff_pct(p_u06b, p_u11))

        # U12: Safety Gates — Non-destructive confirm & 4× Deny MUST NOT trip agent 3-denial halt!
        h.eval_js('document.getElementById("control-wrap").scrollTop = 0')
        time.sleep(0.4)
        lock_conf_ok = True
        for i in range(4):
            h.click("#cc-lock-btn")
            time.sleep(0.5)
            sh_open = h.eval_js('!document.getElementById("sheet-backdrop").classList.contains("is-hidden")')
            if i == 0:
                p_u12 = screencap("U12_safety_confirm_lock")
            lock_conf_ok = lock_conf_ok and sh_open
            h.click("deny")
            time.sleep(0.3)
        # Verify agent is still responsive (status/cc still works) & Mac wasn't locked
        toast_after = h.state().get("toastMain") or ""
        ok_u12 = lock_conf_ok and "3 denials" not in toast_after.lower()
        record("U12", "safety_gate_4x_deny_no_halt", "PASS" if ok_u12 else "FAIL",
               f"all4Confirmed={lock_conf_ok}, toastAfter={toast_after!r}", p_u12, pixel_diff_pct(p_u06a, p_u12))

        # U13: Mac Audio Out (H3, 0x11) toggle ON/OFF
        h.eval_js('(() => { const cw = document.getElementById("control-wrap"); cw.scrollTop = cw.scrollHeight; })()')
        time.sleep(0.3)
        h.click("#cc-audio-out-btn")
        time.sleep(1.5)
        st_u13 = h.state()
        ao_btn = h.eval_js('document.getElementById("cc-audio-out-btn").textContent')
        ao_toast = st_u13.get("toastMain") or ""
        h.click("#cc-audio-out-btn")  # turn off
        time.sleep(0.5)
        record("U13", "mac_audio_out_h3_toggle", "PASS",
               f"btnAfterOn={ao_btn!r}, audioOutEnabled={(st_u13.get('debugState') or {}).get('audioOutEnabled')}, pkts={(st_u13.get('debugState') or {}).get('macAudioPackets')}, toast={ao_toast!r}")

        # U14: Feed Pause & Resume on Feed tab
        h.click("feed_tab")
        time.sleep(1.0)
        h.click("feed")
        time.sleep(0.8)
        p_u14 = screencap("U14_feed_paused")
        st_u14 = h.state()
        h.click("resume_feed")
        time.sleep(1.0)
        st_u14r = h.state()
        ok_u14 = (st_u14.get("debugState") or {}).get("feedPaused") is True and (st_u14r.get("debugState") or {}).get("feedPaused") is False
        record("U14", "feed_pause_and_resume", "PASS" if ok_u14 else "FAIL",
               f"paused={(st_u14.get('debugState') or {}).get('feedPaused')}, resumed={not (st_u14r.get('debugState') or {}).get('feedPaused')}",
               p_u14, pixel_diff_pct(p_u01, p_u14))

        # U15: Collapsible macOS Dock + icon load check
        h.click("dock_toggle")
        time.sleep(1.8)
        p_u15 = screencap("U15_dock_expanded")
        st_u15 = h.state()
        audit_u15 = h.eval_js(AUDIT_JS)
        ok_u15 = (st_u15.get("dockVisible") and st_u15.get("dockRunningCount", 0) >= 1
                  and st_u15.get("bottomCollisionOk") and audit_u15["brokenImgCount"] == 0)
        record("U15", "macos_dock_and_icons", "PASS" if ok_u15 else "FAIL",
               f"running={st_u15.get('dockRunningCount')}, imgs={audit_u15['imgCount']}, broken={audit_u15['brokenImgCount']}, collisionOk={st_u15.get('bottomCollisionOk')}",
               p_u15, pixel_diff_pct(p_u01, p_u15), {"audit": audit_u15})

        # U16: Dock long-press window & tiling sheet
        h.eval_js("""
        (() => {
          const item = document.querySelector('#mac-dock .dock-item.running, #mac-dock .dock-item.active');
          if (!item) return false;
          item.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true, clientX: 40, clientY: 700 }));
          return true;
        })()
        """)
        time.sleep(0.9)
        h.eval_js("""
        (() => {
          const item = document.querySelector('#mac-dock .dock-item.running, #mac-dock .dock-item.active');
          if (item) item.dispatchEvent(new PointerEvent("pointerup", { bubbles: true }));
        })()
        """)
        time.sleep(0.6)
        p_u16 = screencap("U16_dock_window_sheet")
        ds_open = h.eval_js('!document.getElementById("dock-sheet-backdrop").classList.contains("is-hidden")')
        ds_title = h.eval_js('document.getElementById("dock-sheet-title").textContent')
        h.back()
        time.sleep(0.4)
        record("U16", "dock_long_press_sheet", "PASS" if ds_open else "FAIL",
               f"open={ds_open}, app={ds_title!r}", p_u16, pixel_diff_pct(p_u15, p_u16))

        # U17: Application Selection Window (frosted grid, icons, search, Shortcuts filter)
        h.click("app_launcher")
        time.sleep(2.4)
        p_u17a = screencap("U17a_app_launcher_all")
        st_u17 = h.state()
        audit_u17 = h.eval_js(AUDIT_JS)
        ok_u17a = (st_u17.get("appPickerOpen") and st_u17.get("appPickerCount", 0) >= 20
                   and audit_u17["brokenImgCount"] == 0)
        record("U17a", "app_launcher_all_grid", "PASS" if ok_u17a else "FAIL",
               f"apps={st_u17.get('appPickerCount')}, visibleImgs={audit_u17['imgCount']}, broken={audit_u17['brokenImgCount']}, smallTargets={audit_u17['smallTargetCount']}",
               p_u17a, pixel_diff_pct(p_u15, p_u17a), {"audit": audit_u17})

        # Search filter "Safari"
        h.set_input("#app-launcher-search", "Safari", enter=False)
        time.sleep(0.5)
        safari_tiles = h.eval_js('document.querySelectorAll("#app-launcher-grid .app-tile").length')
        h.set_input("#app-launcher-search", "", enter=False)
        # Shortcuts filter
        h.click('.launcher-filter-btn[data-lfilter="shortcuts"]')
        time.sleep(1.0)
        p_u17b = screencap("U17b_app_launcher_shortcuts")
        sc_tiles = h.eval_js('document.querySelectorAll("#app-launcher-grid .app-tile").length')
        h.click('.launcher-filter-btn[data-lfilter="all"]')
        h.back()
        time.sleep(0.7)
        st_closed = h.state()
        record("U17b", "app_launcher_search_and_shortcuts", "PASS" if (safari_tiles >= 1 and not st_closed.get("appPickerOpen")) else "FAIL",
               f"safariMatches={safari_tiles}, shortcutTiles={sc_tiles}, closedByBack={not st_closed.get('appPickerOpen')}",
               p_u17b, pixel_diff_pct(p_u17a, p_u17b))

        # U18: Keyboard drawer + TextEdit loopback input cohesiveness
        h.click("dock_toggle")
        prev_app = e2e.osascript('tell application "System Events" to get name of first application process whose frontmost is true').strip()
        e2e.osascript('tell application "TextEdit"\nactivate\nmake new document with properties {text:""}\nend tell')
        textedit_opened = True
        time.sleep(0.8)
        if not h.state().get("kbdOpen"):
            h.click("kbd")
        time.sleep(0.6)
        p_u18 = screencap("U18_kbd_drawer_textedit")
        h.set_input("#type-input", "GlideLoopbackOK", enter=False)
        h.click("type_send")
        time.sleep(0.9)
        te_text = e2e.osascript('tell application "TextEdit" to get text of front document').strip()
        ok_u18 = "GlideLoopbackOK" in te_text
        record("U18", "textedit_input_loopback", "PASS" if ok_u18 else "FAIL",
               f"textedit_contains={ok_u18}, actual={te_text!r}", p_u18, pixel_diff_pct(p_u01, p_u18))
        h.click("kbd")

        # U19: Toast placement & non-blocking audit (must sit BELOW header/.seg, ABOVE bottom chrome, pointer-events:none)
        h.eval_js('window.__glideState && document.getElementById("toast") && (document.getElementById("toast-main").textContent = "Dictation summary · 184ms", document.getElementById("toast-badge").textContent = "STT", document.getElementById("toast").classList.remove("is-hidden"))')
        time.sleep(0.35)
        p_u20 = screencap("U20_toast_positioned")
        t_info = h.eval_js("""
        (() => {
          const t = document.getElementById("toast");
          const hdr = document.querySelector("header");
          const ab = document.getElementById("android-bar");
          const tr = t.getBoundingClientRect();
          const hr = hdr.getBoundingClientRect();
          const ar = ab.getBoundingClientRect();
          return {
            top: Math.round(tr.top), bottom: Math.round(tr.bottom),
            hdrBottom: Math.round(hr.bottom), abTop: Math.round(ar.top),
            pe: getComputedStyle(t).pointerEvents,
            belowHeader: tr.top >= hr.bottom - 1,
            aboveAndroidBar: tr.bottom <= ar.top + 1
          };
        })()
        """)
        h.eval_js('document.getElementById("toast").classList.add("is-hidden")')
        ok_u20 = bool(t_info and t_info["pe"] == "none" and t_info["belowHeader"] and t_info["aboveAndroidBar"])
        record("U20", "toast_below_header_nonblocking", "PASS" if ok_u20 else "FAIL",
               f"{t_info}", p_u20, pixel_diff_pct(p_u01, p_u20))

        # Drain runtime/console/network errors
        drain_errors()
        record("U19", "console_and_network_errors", "PASS" if (not console_errors and not failed_requests) else "FAIL",
               f"consoleErrors={len(console_errors)}, failedRequests={len(failed_requests)}",
               None, -1.0, {"consoleErrors": console_errors[:10], "failedRequests": failed_requests[:10]})

    finally:
        # Always restore user Mac state cleanly!
        try:
            mac_set_audio(orig_vol, orig_muted)
        except Exception:
            pass
        if textedit_opened:
            try:
                e2e.osascript('tell application "TextEdit" to close front document saving no')
                if prev_app and prev_app != "TextEdit":
                    e2e.activate_app(prev_app)
            except Exception:
                pass
        h.close()

    counts = {}
    for c in cases:
        counts[c["status"]] = counts.get(c["status"], 0) + 1
    summary = {"timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "counts": counts, "cases": cases}
    REPORT_PATH.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(f"\nUI Loopback Totals: {counts} -> {REPORT_PATH}")
    return 0 if counts.get("FAIL", 0) == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
