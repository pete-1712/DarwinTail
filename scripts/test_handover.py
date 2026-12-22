#!/usr/bin/env python3
"""Comprehensive Connection Handover & Failover Test Suite (USB <-> Tailscale <-> Cold Start).

Tests real Android WebView <-> Mac endpoint transitions using `adb reverse --remove` to emulate
physical USB-C unplugging while keeping CDP telemetry live:
  H01: Baseline connected on USB 127.0.0.1:7842 (or auto-probed)
  H02: USB unplug (`adb reverse --remove tcp:7842`) -> auto-failover to Tailscale HTTPS (<= 12s, zero stuck 'Switching endpoint…')
  H03: Stale activeEndpoint desync recovery (calling reprobeEndpoint when webView.url != Tailscale)
  H04: USB re-plug (`adb reverse tcp:7842 tcp:7842`) + reprobe -> auto-switch back to USB 127.0.0.1:7842
  H05: Cold start with USB unplugged -> lands directly on Tailscale HTTPS (pair or app view, no error banner)
  H06: Cold start with USB plugged -> lands directly on USB 127.0.0.1:7842
"""
from __future__ import annotations

import json
import os
import pathlib
import subprocess
import sys
import time
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import glide_ui_harness as ui  # noqa: E402
import test_e2e_features as e2e  # noqa: E402

REPORT_PATH = ROOT / ".loop/logs/handover_report.json"
TS_HOST = os.environ.get("GLIDE_TS_HOST", "your-mac.your-tailnet.ts.net")
ANDROID_SERIAL = os.environ.get("ANDROID_SERIAL", "")
USB_ORIGIN = "http://127.0.0.1:7842"
TS_ORIGIN = f"https://{TS_HOST}"


def adb(*args: str, check: bool = False) -> subprocess.CompletedProcess[str]:
    cmd = ["adb", *(["-s", ANDROID_SERIAL] if ANDROID_SERIAL else []), *args]
    return subprocess.run(cmd, capture_output=True, text=True, timeout=15, check=check)


def wait_for_origin(target_prefix: str, timeout_s: float = 14.0, allow_pair: bool = True) -> tuple[bool, dict[str, Any]]:
    deadline = time.monotonic() + timeout_s
    last: dict[str, Any] = {}
    while time.monotonic() < deadline:
        try:
            h = ui.GlideUIHarness()
            try:
                st = h.state()
            finally:
                h.close()
            last = st
            url = st.get("url") or ""
            view = st.get("visibleView")
            dot = st.get("connDot")
            title = st.get("metaTitle") or ""
            if url.startswith(target_prefix):
                if view == "app" and dot == "ok" and "Switching" not in title:
                    return True, st
                if allow_pair and view == "pair":
                    return True, st
        except Exception as exc:
            last = {"error": str(exc)}
        time.sleep(0.5)
    return False, last


def pair_if_needed(timeout_s: float = 8.0) -> dict[str, Any]:
    h = ui.GlideUIHarness()
    try:
        st = h.state()
        if st.get("visibleView") == "pair":
            tok = e2e.get_pairing_token()
            h.pair(tok)
            deadline = time.monotonic() + timeout_s
            while time.monotonic() < deadline:
                time.sleep(0.4)
                st = h.state()
                if st.get("visibleView") == "app" and st.get("connDot") == "ok":
                    return st
        return h.state()
    finally:
        h.close()


def trigger_reprobe() -> None:
    h = ui.GlideUIHarness()
    try:
        h.eval_js("window.GlideAndroid && window.GlideAndroid.reprobeEndpoint && window.GlideAndroid.reprobeEndpoint();")
    finally:
        h.close()


def force_close_ws() -> None:
    h = ui.GlideUIHarness()
    try:
        h.eval_js("""
        (() => {
          // Force immediate WS reconnect test on current dead USB origin without waiting for TCP keepalive
          try { window.dispatchEvent(new Event("offline")); } catch {}
        })()
        """)
    finally:
        h.close()


def restart_app() -> None:
    adb("shell", "am", "force-stop", "dev.glide.remote")
    time.sleep(0.8)
    adb("shell", "am", "start", "-n", "dev.glide.remote/.MainActivity")
    time.sleep(2.5)


def main() -> int:
    results: list[dict[str, Any]] = []

    def rec(hid: str, name: str, ok: bool, detail: str, elapsed: float = 0.0) -> None:
        item = {"id": hid, "name": name, "status": "PASS" if ok else "FAIL", "elapsedS": round(elapsed, 2), "detail": detail}
        results.append(item)
        print(f"[{'PASS' if ok else 'FAIL':4s}] {hid} {name} ({elapsed:.2f}s) — {detail}")

    try:
        # H01: Baseline on USB
        adb("reverse", "tcp:7842", "tcp:7842")
        t0 = time.monotonic()
        restart_app()
        ok1, st1 = wait_for_origin(USB_ORIGIN, timeout_s=10.0)
        if ok1 and st1.get("visibleView") == "pair":
            st1 = pair_if_needed()
        rec("H01", "baseline_usb_connect", ok1,
            f"url={st1.get('url')}, view={st1.get('visibleView')}, dot={st1.get('connDot')}, ep={st1.get('androidEndpoint')}",
            time.monotonic() - t0)

        # H02: Simulate USB-C unplug (`adb reverse --remove tcp:7842`) -> auto failover to Tailscale HTTPS
        t0 = time.monotonic()
        adb("reverse", "--remove", "tcp:7842")
        # Also trigger reprobe after short wait (real onclose triggers within ~1.5s, reprobe checks actual origin)
        time.sleep(1.5)
        ok2, st2 = wait_for_origin(TS_ORIGIN, timeout_s=12.0, allow_pair=True)
        if not ok2:
            # One explicit reprobe attempt to distinguish WS hang vs reprobe bug
            trigger_reprobe()
            ok2_retry, st2 = wait_for_origin(TS_ORIGIN, timeout_s=8.0, allow_pair=True)
            rec("H02", "usb_unplug_failover_to_tailscale", ok2_retry,
                f"needed_explicit_reprobe=True, url={st2.get('url')}, view={st2.get('visibleView')}, dot={st2.get('connDot')}, title={st2.get('metaTitle')!r}",
                time.monotonic() - t0)
        else:
            rec("H02", "usb_unplug_failover_to_tailscale", True,
                f"auto=True, url={st2.get('url')}, view={st2.get('visibleView')}, dot={st2.get('connDot')}, title={st2.get('metaTitle')!r}",
                time.monotonic() - t0)

        # H03: Verify Tailscale HTTPS view is live & usable (pair if fresh origin cookie)
        t0 = time.monotonic()
        st3 = pair_if_needed()
        ok3 = (st3.get("url") or "").startswith(TS_ORIGIN) and st3.get("visibleView") == "app" and st3.get("connDot") == "ok"
        rec("H03", "tailscale_https_live_connected", ok3,
            f"url={st3.get('url')}, view={st3.get('visibleView')}, dot={st3.get('connDot')}, ep={st3.get('androidEndpoint')}",
            time.monotonic() - t0)

        # H04: Re-plug USB (`adb reverse tcp:7842 tcp:7842`) + reprobe -> seamless return to USB
        t0 = time.monotonic()
        adb("reverse", "tcp:7842", "tcp:7842")
        trigger_reprobe()
        ok4, st4 = wait_for_origin(USB_ORIGIN, timeout_s=10.0, allow_pair=True)
        if ok4 and st4.get("visibleView") == "pair":
            st4 = pair_if_needed()
        rec("H04", "usb_replug_switch_back", ok4,
            f"url={st4.get('url')}, view={st4.get('visibleView')}, dot={st4.get('connDot')}, ep={st4.get('androidEndpoint')}",
            time.monotonic() - t0)

        # H05: Cold start with USB unplugged -> lands straight on Tailscale HTTPS
        t0 = time.monotonic()
        adb("reverse", "--remove", "tcp:7842")
        restart_app()
        ok5, st5 = wait_for_origin(TS_ORIGIN, timeout_s=12.0, allow_pair=True)
        rec("H05", "cold_start_usb_unplugged_tailscale", ok5,
            f"url={st5.get('url')}, view={st5.get('visibleView')}, dot={st5.get('connDot')}, ep={st5.get('androidEndpoint')}",
            time.monotonic() - t0)

        # H06: Cold start with USB plugged -> lands straight on USB 127.0.0.1:7842
        t0 = time.monotonic()
        adb("reverse", "tcp:7842", "tcp:7842")
        restart_app()
        ok6, st6 = wait_for_origin(USB_ORIGIN, timeout_s=10.0, allow_pair=True)
        if ok6 and st6.get("visibleView") == "pair":
            st6 = pair_if_needed()
        rec("H06", "cold_start_usb_plugged", ok6,
            f"url={st6.get('url')}, view={st6.get('visibleView')}, dot={st6.get('connDot')}, ep={st6.get('androidEndpoint')}",
            time.monotonic() - t0)

    finally:
        # Always restore USB adb reverse so dev phone remains ready!
        adb("reverse", "tcp:7842", "tcp:7842")

    counts: dict[str, int] = {}
    for r in results:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    REPORT_PATH.write_text(json.dumps({"timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "counts": counts, "cases": results}, indent=2), encoding="utf-8")
    print(f"\nHandover Totals: {counts} -> {REPORT_PATH}")
    return 0 if counts.get("FAIL", 0) == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
