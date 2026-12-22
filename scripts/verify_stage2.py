#!/usr/bin/env python3
"""Deterministic Stage 2 Loop Verification Suite (Checker role).

Independently audits:
  --gate pwa : Extracts inline JS from RemotePWA.swift, runs `node --check`,
               checks zero ScriptProcessorNode, required Android UX hooks,
               manifest JSON validity, and 192x192 / 512x512 PNG assets.
  --gate host: Checks static invariants in Glide Swift sources (dynamic hvcC
               parser, subsampling "auto", DictationSession, focus_state,
               clipboard SecretScrubber, InputExecutor commands, /healthz).
  --gate apk : Verifies android-shell/debug APK exists, is a valid ZIP with
               classes.dex + AndroidManifest.xml, checks permissions/queries
               via aapt2, and verifies required MainActivity.kt hooks.
  --gate all : Runs host, pwa, and apk gates and prints JSON summary.
"""
from __future__ import annotations

import argparse
import base64
import json
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
GLIDE = ROOT / "glide"
REMOTE_SERVER = GLIDE / "Sources/GlideCore/Remote/RemoteServer.swift"
REMOTE_PWA = GLIDE / "Sources/GlideCore/Remote/RemotePWA.swift"
VT_ENCODER = GLIDE / "Sources/GlideCore/Remote/VideoToolboxEncoder.swift"
ANDROID_DIR = ROOT / "android-shell"
APK_PATH = ANDROID_DIR / "app/build/outputs/apk/debug/app-debug.apk"
MAIN_KT = ANDROID_DIR / "app/src/main/java/dev/glide/remote/MainActivity.kt"
MANIFEST_XML = ANDROID_DIR / "app/src/main/AndroidManifest.xml"


def extract_swift_raw_string(source: str, var_name: str) -> str:
    m = re.search(rf'public static let {re.escape(var_name)}\s*=\s*(#+)"""\n(.*?)\n\s*"""\1', source, re.S)
    if m:
        return m.group(2)
    m = re.search(rf'public static let {re.escape(var_name)}\s*=\s*"""\n(.*?)\n\s*"""', source, re.S)
    if m:
        return m.group(1)
    raise ValueError(f"Could not extract {var_name} from Swift source")


def parse_png_dims(raw: bytes) -> tuple[int, int] | None:
    if len(raw) < 24 or raw[:8] != b"\x89PNG\r\n\x1a\n" or raw[12:16] != b"IHDR":
        return None
    w, h = struct.unpack(">II", raw[16:24])
    return w, h


def check_host() -> dict:
    errors: list[str] = []
    checks: dict[str, bool] = {}

    rs = REMOTE_SERVER.read_text(encoding="utf-8")
    vt = VT_ENCODER.read_text(encoding="utf-8")

    # 1. Dynamic hvcC parser
    checks["vt_no_hardcoded_hevc"] = '"hvc1.1.6.L93.B0"' not in vt
    checks["vt_has_hvcc_parser"] = "parseHVCCCodecString" in vt
    if not checks["vt_no_hardcoded_hevc"]:
        errors.append("VideoToolboxEncoder.swift still contains hardcoded hvc1.1.6.L93.B0")
    if not checks["vt_has_hvcc_parser"]:
        errors.append("VideoToolboxEncoder.swift missing parseHVCCCodecString")

    # 2. Legacy tiles/list/hints removed from RemoteServer; coercion intact
    checks["server_tiles_removed"] = "tileEncoders" not in rs and "TileDiffEncoder" not in rs
    checks["server_hints_removed"] = 'case "hints":' not in rs
    checks["server_list_removed"] = 'case "refresh_elements":' not in rs and 'case "click_index":' not in rs
    checks["server_tier_coercion"] = "RemoteMirrorTier.parse(" in rs
    for k in ("server_tiles_removed", "server_hints_removed", "server_list_removed", "server_tier_coercion"):
        if not checks[k]:
            errors.append(f"RemoteServer.swift failed Feed-only invariant: {k}")

    # 3. DictationSession + RemoteVoiceMode
    checks["dictation_session_wired"] = "DictationSession" in rs and "dictation.handle(" in rs
    checks["voice_mode_routing"] = "voice_mode" in rs or "voiceMode" in rs
    for k in ("dictation_session_wired", "voice_mode_routing"):
        if not checks[k]:
            errors.append(f"RemoteServer.swift missing {k}")

    # 4. focus_state push
    checks["focus_state_push"] = '"focus_state"' in rs and "isSecure" in rs
    if not checks["focus_state_push"]:
        errors.append("RemoteServer.swift missing focus_state push with isSecure")

    # 5. Exposed remote commands
    required_cases = [
        'case "type_text":',
        'case "key":',
        'case "drag":',
        'case "move_delta":',
        'case "clipboard_get":',
        'case "clipboard_set":',
        'case "analyze":',
        'case "voice_mode":',
    ]
    for c in required_cases:
        ok = c in rs
        checks[f"ws_{c}"] = ok
        if not ok:
            errors.append(f"RemoteServer.swift missing WS handler {c}")

    # 6. SecretScrubber on clipboard_get
    checks["clipboard_secret_scrubbed"] = "SecretScrubber.scrub" in rs
    if not checks["clipboard_secret_scrubbed"]:
        errors.append("RemoteServer.swift missing SecretScrubber.scrub for clipboard")

    # 7. HTTP routes
    for route in ('"/healthz"', '"/icon-192.png"', '"/icon-512.png"', '"/api/apps"', '"/api/app-icon"', '"/api/deck"'):
        ok = route in rs
        checks[f"http_{route}"] = ok
        if not ok:
            errors.append(f"RemoteServer.swift missing HTTP route {route}")

    # 7c. Deck Phase 2 backend invariants
    deck_cases = [
        ("deck_tier_case", "case deck"),
        ("deck_128kb_cap", "131_072"),
        ("deck_ws_get", 'case "deck_get":'),
        ("deck_ws_save", 'case "deck_save":'),
        ("deck_ws_reset", 'case "deck_reset_presets":'),
        ("deck_ws_action", 'case "deck_action":'),
        ("deck_ws_slider", 'case "deck_slider":'),
        ("deck_ws_mod_reset", 'case "modifiers_reset":'),
        ("deck_feed_paused", "client.tier == .deck"),
        ("deck_put_route", 'req.method == "PUT" && req.path == "/api/deck"'),
    ]
    for k, needle in deck_cases:
        ok = needle in rs
        checks[k] = ok
        if not ok:
            errors.append(f"RemoteServer.swift missing Deck Phase 2 requirement: {needle}")

    # 7b. Next-Phase Milestone 1 backend contracts (HTTP caching/304/413, CC, Dock, Shortcuts, SafetyGate)
    np_cases = [
        ("np_auth_helper", "authenticatedIdentity("),
        ("np_http_304", "status: 304"),
        ("np_http_413", "status: 413"),
        ("np_icon_cache_ctrl", "private, max-age=86400"),
        ("np_cc_subscribe", 'case "cc_subscribe":'),
        ("np_cc_action", 'case "cc_action":'),
        ("np_dock_windows", 'case "dock_windows":'),
        ("np_dock_action", 'case "dock_action":'),
        ("np_shortcuts_list", 'case "shortcuts_list":'),
        ("np_direct_safety_gate", "allowDirectInput("),
        ("np_control_tier", "client.tier == .control"),
    ]
    for k, needle in np_cases:
        ok = needle in rs
        checks[k] = ok
        if not ok:
            errors.append(f"RemoteServer.swift missing Next-Phase requirement: {needle}")

    # 8. No TODO/stub markers in added code paths
    checks["no_todo_stubs"] = "fatalError(" not in rs and "TODO(" not in rs
    if not checks["no_todo_stubs"]:
        errors.append("RemoteServer.swift contains fatalError/TODO stub")

    return {"gate": "host", "ok": not errors, "checks": checks, "errors": errors}


def check_pwa() -> dict:
    errors: list[str] = []
    checks: dict[str, bool] = {}

    src = REMOTE_PWA.read_text(encoding="utf-8")
    try:
        html = extract_swift_raw_string(src, "indexHTML")
        manifest_str = extract_swift_raw_string(src, "manifestJSON")
    except ValueError as e:
        return {"gate": "pwa", "ok": False, "checks": checks, "errors": [str(e)]}

    # 1. Extract inline <script> and syntax check with node --check
    sm = re.search(r"<script>(.*?)</script>", html, re.S)
    if not sm:
        errors.append("No inline <script> block found in RemotePWA.indexHTML")
        checks["js_syntax"] = False
    else:
        js = sm.group(1)
        with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as tf:
            tf.write(js)
            tmp_js = pathlib.Path(tf.name)
        try:
            proc = subprocess.run(["node", "--check", str(tmp_js)], capture_output=True, text=True, timeout=15)
            checks["js_syntax"] = proc.returncode == 0
            if proc.returncode != 0:
                errors.append(f"node --check failed: {proc.stderr.strip()}")
        finally:
            tmp_js.unlink(missing_ok=True)

        # 2. No deprecated ScriptProcessorNode; uses AudioWorkletNode + Blob URL
        checks["no_script_processor"] = "createScriptProcessor" not in js and "ScriptProcessorNode" not in js
        checks["uses_audio_worklet"] = "AudioWorkletNode" in js and "audioWorklet.addModule" in js and "new Blob" in js
        # 3. Android UX hooks
        hooks = {
            "contextmenu_suppressed": "contextmenu" in js,
            "visual_viewport_resize": "visualViewport" in js,
            "popstate_back": "popstate" in js and "window.glideBack" in js,
            "native_ptt_bridge": "window.glidePTT" in js,
            "focus_state_handler": 'msg.type === "focus_state"' in js,
            "drag_gesture": 'type: "drag"' in js,
            "move_delta_gesture": 'type: "move_delta"' in js,
            "type_text_msg": 'type: "type_text"' in js,
            "key_msg": 'type: "key"' in js,
            "clipboard_msgs": 'type: "clipboard_get"' in js and 'type: "clipboard_set"' in js,
            "analyze_msg": 'type: "analyze"' in js,
            "dictate_mode_default": 'let voiceMode = "dictate"' in js and 'voiceMode = "dictate"' in js,
            "dictate_seq_0x12": "pkt[0] = 0x12" in js and "setUint32(1, seq >>> 0, false)" in js,
            "dictate_audio_resume": 'type: "audio_resume"' in js and "audio_ack" in js and "transcript_commit" in js,
            "dictate_retry_ring": "DICTATE_RING_MAX_CHUNKS = 750" in js,
            "dictate_tap_lock": "TAP_LOCK_MS = 280" in js,
            "no_voice_mode_sender": 'type: "voice_mode"' not in js,
            "bt_kbd_meta_alt": "Meta" in js and "cmd" in js and "Alt" in js and "opt" in js,
            "single_script_tag": html.count("</script>") == 1,
            "cc_ws_wired": "cc_subscribe" in js and "cc_action_result" in js,
            "dock_ws_wired": "dock_state" in js and "dock_windows" in js and "dock_action_result" in js,
            "launcher_api_wired": "/api/apps" in js and "/api/app-icon" in js and "shortcuts_list" in js,
            "pending_approval_migrated": "pendingCommand =" not in js and "pendingApproval" in js,
            "deck_ws_wired": "deck_get" in js and "deck_state" in js and "deck_action" in js and "deck_slider" in js and "modifiers_reset" in js,
            "deck_save_wired": "deck_save" in js and "deck_save_result" in js and "deck_reset_presets" in js,
            "deck_conflict_wired": "conflict" in js and "Keep Mine (Overwrite)" in js and "Reload Mac" in js,
            "deck_inline_action": "inlineAction" in js,
            "deck_edit_mode_state": "deckEditMode" in js,
            "deck_slider_suppress": "sliderSuppressUntil" in js,
        }
        checks.update(hooks)
        for k, v in list(checks.items()):
            if k != "js_syntax" and not v:
                errors.append(f"RemotePWA JS missing requirement: {k}")

    # 4. Required UI elements in HTML (and decluttered legacy controls removed)
    removed_ids = [
        "voice-mode-seg",
        "cc-voice-seg",
        "cc-delegation-seg",
        "hints-btn",
        "hints-layer",
        "list-wrap",
        "list-items",
    ]
    for uid in removed_ids:
        ok = f'id="{uid}"' not in html
        checks[f"removed_ui_{uid}"] = ok
        if not ok:
            errors.append(f"RemotePWA HTML still contains removed element id=\"{uid}\"")

    checks["feed_tab_present"] = 'data-tier="video" role="tab" aria-selected="true" class="active">Feed</button>' in html
    checks["deck_tab_present"] = 'data-tier="deck" role="tab" aria-selected="false">Deck</button>' in html
    checks["tiles_tab_removed"] = 'data-tier="tiles"' not in html
    checks["list_tab_removed"] = 'data-tier="semantic"' not in html
    for k in ("feed_tab_present", "deck_tab_present", "tiles_tab_removed", "list_tab_removed"):
        if not checks[k]:
            errors.append(f"RemotePWA HTML failed tab invariant: {k}")

    ui_ids = [
        "deck-wrap",
        "deck-bar",
        "deck-pages",
        "deck-grid",
        "deck-sync",
        "deck-edit-btn",
        "deck-edit-bar",
        "deck-sel-bar",
        "deck-add-btn",
        "deck-undo-btn",
        "deck-reset-btn",
        "deck-done-btn",
        "deck-sheet-backdrop",
        "deck-dim-btn",
        "deck-fullscreen-btn",
        "deck-exit-pill",
        "toast-action",
        "dictate-strip",
        "dictate-timer",
        "dictate-sync",
        "dictate-committed",
        "dictate-partial",
        "dictate-stop-btn",
        "dictate-dismiss-btn",
        "touch-mode-btn",
        "drag-mode-btn",
        "kbd-toggle-btn",
        "kbd-drawer",
        "clip-get-btn",
        "clip-set-btn",
        "secure-warn",
        "analyze-btn",
        "lock-vnc-btn",
        "control-wrap",
        "cc-sheet-backdrop",
        "mac-dock",
        "dock-toggle-btn",
        "app-launcher-backdrop",
        "app-launcher-search",
        "app-launcher-close",
        "dock-sheet-backdrop",
    ]
    for uid in ui_ids:
        ok = f'id="{uid}"' in html
        checks[f"ui_{uid}"] = ok
        if not ok:
            errors.append(f"RemotePWA HTML missing element id=\"{uid}\"")

    # 5. Manifest JSON + PNG icons
    try:
        manifest = json.loads(manifest_str)
        icons = manifest.get("icons", [])
        sizes = {ic.get("sizes") for ic in icons}
        checks["manifest_valid_json"] = True
        checks["manifest_192_512"] = "192x192" in sizes and "512x512" in sizes
        if not checks["manifest_192_512"]:
            errors.append(f"manifest.webmanifest missing 192x192/512x512 icons (found: {sizes})")
    except json.JSONDecodeError as e:
        checks["manifest_valid_json"] = False
        errors.append(f"Invalid manifestJSON: {e}")

    for sz, var in ((192, "icon192PNGBase64"), (512, "icon512PNGBase64")):
        m = re.search(rf'static let {var}\s*=\s*"([A-Za-z0-9+/=]+)"', src)
        if not m:
            checks[f"png_{sz}"] = False
            errors.append(f"RemotePWA.swift missing {var}")
            continue
        raw = base64.b64decode(m.group(1))
        dims = parse_png_dims(raw)
        ok = dims == (sz, sz)
        checks[f"png_{sz}"] = ok
        if not ok:
            errors.append(f"{var} invalid PNG dimensions: {dims}, expected ({sz}, {sz})")

    return {"gate": "pwa", "ok": not errors, "checks": checks, "errors": errors}


def find_aapt2() -> str | None:
    bt = pathlib.Path.home() / "Library/Android/sdk/build-tools"
    if bt.exists():
        for d in sorted(bt.iterdir(), reverse=True):
            cand = d / "aapt2"
            if cand.exists():
                return str(cand)
    return shutil.which("aapt2")


def check_apk() -> dict:
    errors: list[str] = []
    checks: dict[str, bool] = {}

    checks["apk_exists"] = APK_PATH.exists() and APK_PATH.stat().st_size > 10_000
    if not checks["apk_exists"]:
        errors.append(f"APK missing or too small: {APK_PATH}")
        return {"gate": "apk", "ok": False, "checks": checks, "errors": errors}

    apk_size = APK_PATH.stat().st_size
    with zipfile.ZipFile(APK_PATH) as zf:
        names = set(zf.namelist())
        checks["apk_has_manifest"] = "AndroidManifest.xml" in names
        checks["apk_has_dex"] = any(n.endswith(".dex") for n in names)
        for k in ("apk_has_manifest", "apk_has_dex"):
            if not checks[k]:
                errors.append(f"APK missing required entry: {k}")

    aapt2 = find_aapt2()
    if aapt2:
        proc = subprocess.run([aapt2, "dump", "badging", str(APK_PATH)], capture_output=True, text=True, timeout=20)
        checks["aapt2_badging_ok"] = proc.returncode == 0
        if proc.returncode != 0:
            errors.append(f"aapt2 failed: {proc.stderr.strip()}")
        else:
            out = proc.stdout
            checks["perm_internet"] = "android.permission.INTERNET" in out
            checks["perm_record_audio"] = "android.permission.RECORD_AUDIO" in out
            for k in ("perm_internet", "perm_record_audio"):
                if not checks[k]:
                    errors.append(f"APK missing permission check: {k}")
    else:
        checks["aapt2_found"] = False
        errors.append("aapt2 not found under ~/Library/Android/sdk/build-tools")

    # Source contract checks on MainActivity.kt (kept thin)
    if MAIN_KT.exists():
        kt = MAIN_KT.read_text(encoding="utf-8")
        loc = sum(1 for ln in kt.splitlines() if ln.strip() and not ln.strip().startswith("//"))
        checks["kt_thin_loc"] = 100 <= loc <= 550
        if not checks["kt_thin_loc"]:
            errors.append(f"MainActivity.kt LOC out of thin-shell range: {loc}")
        kt_hooks = {
            "kt_webview_js": "javaScriptEnabled = true" in kt,
            "kt_dom_storage": "domStorageEnabled = true" in kt,
            "kt_audio_perm_scoped": "RESOURCE_AUDIO_CAPTURE" in kt and "isTrustedHost" in kt,
            "kt_vnc_intent": "vnc" in kt and "ACTION_VIEW" in kt,
            "kt_volume_ptt": "KEYCODE_VOLUME_UP" in kt and "KEYCODE_VOLUME_DOWN" in kt and "window.glidePTT" in kt,
            "kt_healthz_probe": "/healthz" in kt and "127.0.0.1:7842" in kt,
            "kt_keep_screen_on": "FLAG_KEEP_SCREEN_ON" in kt,
            "kt_back_bridge": "window.glideBack" in kt,
            "kt_bt_kbd": "dispatchKeyEvent" in kt,
        }
        checks.update(kt_hooks)
        for k, v in kt_hooks.items():
            if not v:
                errors.append(f"MainActivity.kt missing hook: {k}")
    else:
        checks["kt_exists"] = False
        errors.append(f"Missing {MAIN_KT}")

    if MANIFEST_XML.exists():
        mx = MANIFEST_XML.read_text(encoding="utf-8")
        checks["manifest_queries_vnc"] = 'android:scheme="vnc"' in mx
        if not checks["manifest_queries_vnc"]:
            errors.append("AndroidManifest.xml missing <queries> for vnc:// scheme")

    return {"gate": "apk", "ok": not errors, "apk_bytes": apk_size, "checks": checks, "errors": errors}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--gate", choices=("host", "pwa", "apk", "all"), default="all")
    args = parser.parse_args()

    results = []
    if args.gate in ("host", "all"):
        results.append(check_host())
    if args.gate in ("pwa", "all"):
        results.append(check_pwa())
    if args.gate in ("apk", "all"):
        results.append(check_apk())

    all_ok = all(r["ok"] for r in results)
    print(json.dumps({"ok": all_ok, "results": results}, indent=2))
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
