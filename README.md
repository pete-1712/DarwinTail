# DarwinTail

Control a Mac from an Android phone over Tailscale.

<p align="center">
<img width="1080" height="2340" alt="U15_dock_expanded" src="https://github.com/user-attachments/assets/bdaf23e6-6b4b-4df1-855d-270c693c2470" />
<img width="1080" height="2340" alt="U06a_control_top" src="https://github.com/user-attachments/assets/04a78d6f-957e-4368-aa4e-dd0bb436cb61" />
</p>

This monorepo contains both the macOS host app (`glide/`, based on [wrong-nebula/glide](https://github.com/wrong-nebula/glide)) and the Android client shell (`android-shell/`).

## What It Does

- **Feed:** Live H.264/HEVC screen stream from the Mac to the phone using VideoToolbox and WebCodecs, with touch, trackpad, drag, scroll, pinch-zoom, and keyboard input.
- **Deck:** Customizable button, toggle, slider, and dial grid (portrait `4×6`, landscape `8×3`, optional full-screen docked mode). Supports hotkeys, text paste, multi-step macros, Apple Shortcuts, saved workflows, window tiling, and volume/brightness/media controls. Layouts sync to `~/Library/Application Support/Glide/deck.json` and can be edited on the phone or Mac.
- **Control:** macOS toggles and sliders (Wi-Fi, Bluetooth, AirDrop, Dark Mode, Stage Manager, Low Power, Mute, volume, brightness, keyboard backlight, media playback, lock, sleep, keep awake, virtual display, and dock/app launcher).
- **Stats:** Live CPU, memory, swap, network, disk, battery, thermal state, and top processes.
- **Voice dictation:** Push-to-talk or tap-to-lock dictation streamed from the phone mic over WebSocket and transcribed locally on the Mac with Parakeet Unified and Silero VAD, typing directly into the focused cursor. Blocked automatically in secure password fields and when the Mac is locked.

## Repository Layout

- `glide/` — macOS host app (`Glide.app`), `glide` CLI, MCP server, and embedded mobile web UI (`RemotePWA.swift`).
- `android-shell/` — Thin Android WebView shell (`dev.glide.remote`) that loads the host web UI over Tailscale Serve HTTPS or USB `adb reverse`, with hardware volume-key push-to-talk and `vnc://` handoff for lock-screen unlock.
- `scripts/` — Verification and loopback test scripts.

## Requirements

- **Mac:** Apple Silicon macOS with Xcode / Swift toolchain and [Tailscale](https://tailscale.com/). Accessibility permission is required for input injection; Screen Recording is required for the live Feed; Microphone / model files are required for local voice dictation.
- **Android:** Android device with WebView (WebCodecs support) and Tailscale (or USB debugging for `adb reverse`).
- **Build tools (Android):** JDK 21 and Android SDK (Gradle 8.14).

## Mac Setup

Build and install `Glide.app` and the `glide` CLI:

```bash
cd glide
GLIDE_SIGN_IDENTITY="Glide Local Dev" make install
```

Using a stable local code-signing identity prevents macOS from resetting Accessibility and Screen Recording permissions on rebuilds.

Start the app, then expose it on your tailnet (do not use `tailscale funnel`):

```bash
open -a "$HOME/Applications/Glide.app"
tailscale serve --bg http://127.0.0.1:7842
glide remote token
```

`glide remote status` prints your Tailscale HTTPS URL.

Deck CLI commands:

```bash
glide deck path
glide deck reload
glide deck reset [coding|windows|media|all]
```

## Android Setup

Configure `android-shell/local.properties` with your `sdk.dir`, then build the APK:

```bash
cd android-shell
gradle assembleDebug
```

Install on a connected device:

```bash
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Open the app, enter your Tailscale HTTPS URL (or use USB `adb reverse tcp:7842 tcp:7842` with `http://127.0.0.1:7842`), and pair with the token from `glide remote token`.

For signing release APKs, avoid shipping debug builds publicly.

## Security Notes

- The Mac server binds only to `127.0.0.1` / `::1` or a Tailscale IP and rejects requests carrying `Tailscale-Funnel-Request`.
- Pairing uses a random token stored in macOS Keychain; sessions use HTTP-only SHA-256-hashed cookies.
- Remote dictation and typing refuse to run in secure password fields or while the Mac is locked / off-console.
- `file://` and `shortcuts://` URL launches are disabled; shortcuts, URLs, and risky actions go through `SafetyGate`.
- The Android WebView disables file/content access, restricts JavaScript bridge calls to trusted origins, and allows cleartext HTTP only for `127.0.0.1:7842` / `localhost:7842`.

## Tests

```bash
python3 scripts/verify_stage2.py --gate all
swift run --package-path glide GlideSelfTest
```

Some test scripts in `scripts/` read environment variables instead of hardcoded addresses:

```bash
GLIDE_TS_HOST=your-mac.your-tailnet.ts.net GLIDE_TS_IP=100.x.x.x ANDROID_SERIAL=<serial> python3 scripts/test_tailscale_wireless.py
```

## License

MIT License. Based on [wrong-nebula/glide](https://github.com/wrong-nebula/glide) (`Copyright (c) 2026 wrong-nebula`). See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
