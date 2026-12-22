#!/usr/bin/env python3
"""
Zero-dependency CDP (Chrome DevTools Protocol) API harness for Glide Remote Android WebView.

Connects to @webview_devtools_remote_<pid> via `adb forward` so tests and agents can:
  - Inspect exact live UI/DOM visual state (pair view vs connected app, "Reconnecting...", conn-dot,
    tier, banner, toast, canvas size, hints/list counts, WS readyState, endpoint URL).
  - Trigger every UI control in the background without stealing phone foreground focus.
  - Assert that the visual app state actually matches backend test expectations (closed feedback loop).
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import socket
import struct
import subprocess
import sys
import time
import urllib.request
from typing import Any

PKG = "dev.glide.remote"
DEFAULT_CDP_PORT = int(os.environ.get("GLIDE_CDP_PORT", "9222"))


def _pick_free_port(preferred: int) -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        try:
            s.bind(("127.0.0.1", preferred))
            return preferred
        except OSError:
            s.bind(("127.0.0.1", 0))
            return int(s.getsockname()[1])

ELEMENT_ALIASES: dict[str, str] = {
    "feed_tab": '.seg button[data-tier="video"]',
    "video": '.seg button[data-tier="video"]',
    "deck": '.seg button[data-tier="deck"]',
    "deck_edit": "#deck-edit-btn",
    "deck_add": "#deck-add-btn",
    "deck_undo": "#deck-undo-btn",
    "deck_reset": "#deck-reset-btn",
    "deck_done": "#deck-done-btn",
    "deck_dock": "#deck-fullscreen-btn",
    "deck_dim": "#deck-dim-btn",
    "deck_exit": "#deck-exit-pill",
    "stats": '.seg button[data-tier="stats"]',
    "control": '.seg button[data-tier="control"]',
    "dock_toggle": "#dock-toggle-btn",
    "app_launcher": "#dock-apps-btn",
    "app_search": "#app-launcher-search",
    "app_launcher_close": "#app-launcher-close",
    "feed": "#feed-toggle-btn",
    "resume_feed": "#resume-feed-btn",
    "awake": "#awake-btn",
    "wake": "#wake-btn",
    "vnc": "#lock-vnc-btn",
    "banner_vnc": "#vnc-btn",
    "dictate_strip": "#dictate-strip",
    "dictate_stop": "#dictate-stop-btn",
    "dictate_dismiss": "#dictate-dismiss-btn",
    "ptt": "#ptt-btn",
    "touch": "#touch-mode-btn",
    "drag": "#drag-mode-btn",
    "kbd": "#kbd-toggle-btn",
    "type_send": "#type-send-btn",
    "clip_get": "#clip-get-btn",
    "clip_set": "#clip-set-btn",
    "analyze": "#analyze-btn",
    "stop": "#stop-btn",
    "allow": "#sheet-allow",
    "deny": "#sheet-deny",
    "zoom_reset": "#zoom-reset",
    "pair_submit": "#pair-submit",
}

STATE_JS = r"""
(() => {
  const $ = (id) => document.getElementById(id);
  const vis = (el) => !!(el && !el.classList.contains("hidden") && !el.classList.contains("is-hidden"));
  const dot = $("conn-dot");
  let connDot = "unknown";
  if (dot) {
    if (dot.classList.contains("ok")) connDot = "ok";
    else if (dot.classList.contains("err")) connDot = "err";
    else connDot = "connecting";
  }
  const activeTierBtn = document.querySelector(".seg button.active");
  const activeMods = [...document.querySelectorAll(".kbtn.mod.on")].map((b) => b.dataset.mod);
  const ds = window.__glideState || null;
  const canvas = $("mirror");
  const emptyCanvas = $("empty-canvas");
  const androidEndpoint = (window.GlideAndroid && window.GlideAndroid.getEndpoint)
    ? window.GlideAndroid.getEndpoint() : null;
  const metaTitle = $("meta-title") ? $("meta-title").textContent : "";
  const reconnecting = /reconnecting|switching endpoint/i.test(metaTitle || "");
  return {
    url: location.href,
    origin: location.origin,
    title: document.title,
    androidEndpoint,
    visibleView: vis($("app")) ? "app" : (vis($("pair-view")) ? "pair" : "unknown"),
    pairErr: $("pair-err") ? $("pair-err").textContent : "",
    connDot,
    reconnecting,
    metaTitle,
    metaSub: $("meta-sub") ? $("meta-sub").textContent : "",
    bannerVisible: vis($("banner")),
    bannerMsg: $("banner-msg") ? $("banner-msg").textContent : "",
    secureWarn: vis($("secure-warn")),
    toastVisible: vis($("toast")),
    toastMain: $("toast-main") ? $("toast-main").textContent : "",
    toastBadge: $("toast-badge") ? $("toast-badge").textContent : "",
    tier: activeTierBtn ? activeTierBtn.dataset.tier : null,
    keepAwake: $("awake-btn") ? $("awake-btn").classList.contains("awake") : false,
    voiceMode: ds ? (ds.voiceMode || "dictate") : "dictate",
    dictateStripVisible: vis($("dictate-strip")),
    dictateActive: !!(ds && ds.dictateActive),
    dictateLocked: !!(ds && ds.dictateLocked),
    dictateElapsedSec: ds ? (ds.dictateElapsedSec || 0) : 0,
    dictateTimer: $("dictate-timer") ? $("dictate-timer").textContent : "00:00",
    dictateSync: $("dictate-sync") ? $("dictate-sync").textContent : "",
    dictateCommitted: $("dictate-committed") ? $("dictate-committed").textContent : "",
    dictatePartial: $("dictate-partial") ? $("dictate-partial").textContent : "",
    dictateUnackedChunks: ds ? (ds.dictateUnackedChunks || 0) : 0,
    dictateSessionId: ds ? (ds.dictateSessionId || null) : null,
    inputMode: $("drag-mode-btn") && $("drag-mode-btn").classList.contains("on")
      ? "drag"
      : ($("touch-mode-btn") && $("touch-mode-btn").classList.contains("on") ? "trackpad" : "touch"),
    kbdOpen: vis($("kbd-drawer")),
    activeMods,
    pttArmed: $("ptt-btn") ? $("ptt-btn").classList.contains("armed") : false,
    pttRecording: $("ptt-btn") ? $("ptt-btn").classList.contains("rec") : false,
    sheetOpen: vis($("sheet-backdrop")),
    sheetCmd: $("sheet-cmd") ? $("sheet-cmd").textContent : "",
    canvasWidth: canvas ? canvas.width : 0,
    canvasHeight: canvas ? canvas.height : 0,
    hasFrame: emptyCanvas ? emptyCanvas.classList.contains("hidden") : false,
    controlCenterOpen: vis($("control-wrap")),
    deckOpen: vis($("deck-wrap")),
    deckRevision: window.__glideState ? (window.__glideState.deckRevision ?? null) : null,
    deckActivePageId: window.__glideState ? (window.__glideState.deckActivePageId || null) : null,
    deckEditMode: !!(window.__glideState && window.__glideState.deckEditMode),
    deckDockedFullscreen: !!(window.__glideState && window.__glideState.deckDockedFullscreen),
    deckSheetOpen: !!(window.__glideState && window.__glideState.deckSheetOpen),
    ccSubscribed: !!(window.__glideState && window.__glideState.ccSubscribed),
    ccModulesCount: window.__glideState ? (window.__glideState.ccModulesCount || 0) : 0,
    dockVisible: vis($("mac-dock")),
    dockRunningCount: window.__glideState ? (window.__glideState.dockRunningCount || 0) : 0,
    dockRecentCount: window.__glideState ? (window.__glideState.dockRecentCount || 0) : 0,
    appPickerOpen: vis($("app-launcher-backdrop")),
    appPickerCount: window.__glideState ? (window.__glideState.appPickerCount || 0) : 0,
    bottomCollisionOk: (() => {
      const ids = ["dictate-strip", "mac-dock", "android-bar", "kbd-drawer", "toast"];
      const rects = [];
      for (const id of ids) {
        const el = $(id);
        if (!el || !vis(el)) continue;
        const r = el.getBoundingClientRect();
        if (r.width > 0 && r.height > 0) rects.push([id, r]);
      }
      const footer = document.querySelector("footer");
      if (footer) {
        const fr = footer.getBoundingClientRect();
        if (fr.width > 0 && fr.height > 0) rects.push(["footer", fr]);
      }
      for (let i = 0; i < rects.length; i++) {
        for (let j = i + 1; j < rects.length; j++) {
          const [idA, a] = rects[i];
          const [idB, b] = rects[j];
          const overlapY = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top);
          const overlapX = Math.min(a.right, b.right) - Math.max(a.left, b.left);
          if (overlapX > 2 && overlapY > 2) return false;
        }
      }
      return true;
    })(),
    hasNativeBridge: !!window.GlideAndroid,
    hasDebugState: !!window.__glideState,
    debugState: window.__glideState || null,
  };
})()
"""


class MinimalWS:
    """Minimal RFC 6455 client for local CDP WebSocket endpoints (stdlib only)."""

    def __init__(self, ws_url: str, timeout: float = 10.0):
        assert ws_url.startswith("ws://"), f"Unsupported URL: {ws_url}"
        rest = ws_url[5:]
        host_port, path = rest.split("/", 1)
        path = "/" + path
        if ":" in host_port:
            host, port_s = host_port.split(":", 1)
            port = int(port_s)
        else:
            host, port = host_port, 80

        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(timeout)
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host_port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        )
        self.sock.sendall(req.encode("ascii"))
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("CDP handshake closed prematurely")
            buf += chunk
        head, self.rx = buf.split(b"\r\n\r\n", 1)
        status_line = head.split(b"\r\n", 1)[0].decode("latin1")
        if " 101 " not in status_line:
            raise ConnectionError(f"CDP WS upgrade failed: {status_line}")
        expected = base64.b64encode(
            hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
        ).decode("ascii")
        if expected.lower() not in head.decode("latin1").lower():
            raise ConnectionError("Invalid Sec-WebSocket-Accept from CDP")

    def _read_exact(self, n: int) -> bytes:
        while len(self.rx) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise EOFError("CDP socket closed")
            self.rx += chunk
        out, self.rx = self.rx[:n], self.rx[n:]
        return out

    def send_text(self, text: str) -> None:
        payload = text.encode("utf-8")
        mask = os.urandom(4)
        header = bytearray([0x81])
        ln = len(payload)
        if ln < 126:
            header.append(0x80 | ln)
        elif ln <= 65535:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", ln))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", ln))
        header.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        self.sock.sendall(bytes(header) + masked)

    def recv_frame(self) -> tuple[int, bytes]:
        b0, b1 = self._read_exact(2)
        opcode = b0 & 0x0F
        masked = (b1 & 0x80) != 0
        ln = b1 & 0x7F
        if ln == 126:
            ln = struct.unpack("!H", self._read_exact(2))[0]
        elif ln == 127:
            ln = struct.unpack("!Q", self._read_exact(8))[0]
        mask = self._read_exact(4) if masked else b""
        payload = self._read_exact(ln)
        if masked:
            payload = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        return opcode, payload

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass


def adb(*args: str, check: bool = True) -> str:
    res = subprocess.run(["adb", *args], capture_output=True, text=True, check=check)
    return res.stdout.strip()


def find_webview_socket() -> tuple[str, str]:
    pid = adb("shell", "pidof", PKG, check=False).strip().split()
    if pid:
        sock = f"webview_devtools_remote_{pid[0]}"
        unix = adb("shell", "cat", "/proc/net/unix", check=False)
        if f"@{sock}" in unix:
            return pid[0], sock
    unix = adb("shell", "cat", "/proc/net/unix", check=False)
    for line in unix.splitlines():
        if "@webview_devtools_remote_" in line:
            sock = line.split("@", 1)[1].strip().split()[0]
            p = sock.rsplit("_", 1)[-1]
            if pid and p != pid[0]:
                continue
            return p, sock
    raise RuntimeError(f"No debuggable WebView socket found for {PKG}. Is the app running?")


class GlideUIHarness:
    def __init__(self, port: int = DEFAULT_CDP_PORT, timeout: float = 10.0):
        self.port = _pick_free_port(port)
        self.timeout = timeout
        self.pid, self.socket_name = find_webview_socket()
        adb("forward", f"tcp:{self.port}", f"localabstract:{self.socket_name}")
        targets = self._fetch_targets()
        target = next((t for t in targets if t.get("type") == "page"), None)
        if not target:
            raise RuntimeError(f"No page target exposed by {self.socket_name}: {targets}")
        self.target = target
        self.ws = MinimalWS(target["webSocketDebuggerUrl"], timeout=timeout)
        self._msg_id = 0
        self.events: list[dict[str, Any]] = []

    def _fetch_targets(self) -> list[dict[str, Any]]:
        with urllib.request.urlopen(f"http://127.0.0.1:{self.port}/json/list", timeout=self.timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def call(self, method: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        self._msg_id += 1
        mid = self._msg_id
        self.ws.send_text(json.dumps({"id": mid, "method": method, "params": params or {}}))
        while True:
            op, payload = self.ws.recv_frame()
            if op == 0x9:  # ping
                continue
            if op != 0x1:
                continue
            msg = json.loads(payload.decode("utf-8"))
            if msg.get("id") == mid:
                if "error" in msg:
                    raise RuntimeError(f"CDP error for {method}: {msg['error']}")
                return msg.get("result", {})
            self.events.append(msg)

    def eval_js(self, expr: str, await_promise: bool = True) -> Any:
        res = self.call("Runtime.evaluate", {
            "expression": expr,
            "returnByValue": True,
            "awaitPromise": await_promise,
        })
        if "exceptionDetails" in res:
            raise RuntimeError(f"JS exception: {res['exceptionDetails']}")
        return res.get("result", {}).get("value")

    def state(self) -> dict[str, Any]:
        st = self.eval_js(STATE_JS)
        st["pid"] = self.pid
        return st

    def click(self, selector_or_alias: str) -> dict[str, Any]:
        sel = ELEMENT_ALIASES.get(selector_or_alias, selector_or_alias)
        ok = self.eval_js(f"""
        (() => {{
          const el = document.querySelector({json.dumps(sel)});
          if (!el) return false;
          el.click();
          return true;
        }})()
        """)
        if not ok:
            raise RuntimeError(f"Element not found: {selector_or_alias} ({sel})")
        return self.state()

    def set_input(self, selector: str, value: str, enter: bool = False) -> dict[str, Any]:
        self.eval_js(f"""
        (() => {{
          const el = document.querySelector({json.dumps(selector)});
          if (!el) throw new Error("Input not found: " + {json.dumps(selector)});
          el.focus();
          el.value = {json.dumps(value)};
          el.dispatchEvent(new Event("input", {{ bubbles: true }}));
          if ({str(enter).lower()}) {{
            el.dispatchEvent(new KeyboardEvent("keydown", {{ key: "Enter", bubbles: true, cancelable: true }}));
          }}
          return true;
        }})()
        """)
        return self.state()

    def pair(self, token: str) -> dict[str, Any]:
        self.set_input("#pair-token", token, enter=False)
        return self.click("#pair-submit")

    def press_key(self, key: str) -> dict[str, Any]:
        self.eval_js(f"""
        (() => {{
          const btn = document.querySelector('.kbtn[data-key=' + {json.dumps(key)} + ']');
          if (btn) {{ btn.click(); return true; }}
          document.dispatchEvent(new KeyboardEvent("keydown", {{ key: {json.dumps(key)}, bubbles: true, cancelable: true }}));
          return true;
        }})()
        """)
        return self.state()

    def toggle_mod(self, mod: str) -> dict[str, Any]:
        return self.click(f'.kbtn.mod[data-mod="{mod}"]')

    def ptt(self, active: bool) -> dict[str, Any]:
        self.eval_js(f"window.glidePTT && window.glidePTT({str(active).lower()});")
        return self.state()

    def back(self) -> Any:
        return self.eval_js("window.glideBack ? window.glideBack() : false")

    def probe_healthz(self) -> Any:
        return self.eval_js("""
        (async () => {
          try {
            const r = await fetch("/api/me");
            return { ok: r.ok, status: r.status, body: await r.json() };
          } catch (e) {
            return { ok: false, error: String(e) };
          }
        })()
        """)

    def wait_connected(self, timeout_s: float = 10.0) -> dict[str, Any]:
        deadline = time.monotonic() + timeout_s
        last = {}
        while time.monotonic() < deadline:
            last = self.state()
            if last.get("visibleView") == "app" and last.get("connDot") == "ok" and not last.get("reconnecting"):
                return last
            time.sleep(0.3)
        raise TimeoutError(f"App did not reach connected state within {timeout_s}s: {last}")

    def collect_diagnostics(self, duration_ms: int = 1500) -> dict[str, Any]:
        self.call("Console.enable")
        self.call("Runtime.enable")
        self.call("Network.enable")
        self.events.clear()
        old_to = self.ws.sock.gettimeout()
        self.ws.sock.settimeout(0.2)
        end = time.monotonic() + (duration_ms / 1000.0)
        while time.monotonic() < end:
            try:
                op, payload = self.ws.recv_frame()
                if op == 0x1:
                    self.events.append(json.loads(payload.decode("utf-8")))
            except (socket.timeout, OSError):
                continue
        self.ws.sock.settimeout(old_to)
        ws_events = [e for e in self.events if e.get("method", "").startswith("Network.webSocket")]
        net_fails = [e for e in self.events if e.get("method") == "Network.loadingFailed"]
        console_msgs = [e for e in self.events if e.get("method") in ("Console.messageAdded", "Runtime.exceptionThrown")]
        return {
            "state": self.state(),
            "api_me": self.probe_healthz(),
            "webSocketEvents": ws_events[-15:],
            "networkFailures": net_fails[-15:],
            "consoleEvents": console_msgs[-15:],
        }

    def close(self) -> None:
        self.ws.close()


def assert_visual_healthy(port: int = DEFAULT_CDP_PORT) -> tuple[bool, dict[str, Any]]:
    h = GlideUIHarness(port=port)
    try:
        st = h.state()
        ok = (
            st.get("visibleView") == "app"
            and st.get("connDot") == "ok"
            and not st.get("reconnecting")
        )
        return ok, st
    finally:
        h.close()


def main() -> int:
    ap = argparse.ArgumentParser(description="Glide Remote WebView CDP API Harness")
    ap.add_argument("--port", type=int, default=DEFAULT_CDP_PORT)
    sub = ap.add_subparsers(dest="cmd", required=True)

    sub.add_parser("state")
    sub.add_parser("api-me")
    sub.add_parser("assert-healthy")
    sub.add_parser("back")
    p_diag = sub.add_parser("diag")
    p_diag.add_argument("--ms", type=int, default=2000)
    p_wait = sub.add_parser("wait-connected")
    p_wait.add_argument("--timeout", type=float, default=10.0)
    p_click = sub.add_parser("click")
    p_click.add_argument("target")
    p_pair = sub.add_parser("pair")
    p_pair.add_argument("token")
    p_type = sub.add_parser("type")
    p_type.add_argument("text")
    p_cmd = sub.add_parser("do")
    p_cmd.add_argument("text")
    p_key = sub.add_parser("key")
    p_key.add_argument("chord")
    p_ptt = sub.add_parser("ptt")
    p_ptt.add_argument("active", choices=["true", "false"])
    p_eval = sub.add_parser("eval")
    p_eval.add_argument("js")
    p_nav = sub.add_parser("navigate")
    p_nav.add_argument("url")

    args = ap.parse_args()
    h = GlideUIHarness(port=args.port)
    try:
        if args.cmd == "state":
            out = h.state()
        elif args.cmd == "api-me":
            out = h.probe_healthz()
        elif args.cmd == "diag":
            out = h.collect_diagnostics(args.ms)
        elif args.cmd == "wait-connected":
            out = h.wait_connected(args.timeout)
        elif args.cmd == "assert-healthy":
            st = h.state()
            ok = (
                st.get("visibleView") == "app"
                and st.get("connDot") == "ok"
                and not st.get("reconnecting")
            )
            print(json.dumps({"healthy": ok, "state": st}, indent=2))
            return 0 if ok else 1
        elif args.cmd == "click":
            out = h.click(args.target)
        elif args.cmd == "pair":
            out = h.pair(args.token)
        elif args.cmd == "type":
            out = h.set_input("#type-input", args.text, enter=True)
        elif args.cmd == "do":
            out = h.set_input("#cmd-input", args.text, enter=True)
        elif args.cmd == "key":
            out = h.press_key(args.chord)
        elif args.cmd == "ptt":
            out = h.ptt(args.active == "true")
        elif args.cmd == "back":
            out = {"handled": h.back(), "state": h.state()}
        elif args.cmd == "eval":
            out = {"value": h.eval_js(args.js)}
        elif args.cmd == "navigate":
            out = h.call("Page.navigate", {"url": args.url})
        print(json.dumps(out, indent=2))
        return 0
    finally:
        h.close()


if __name__ == "__main__":
    sys.exit(main())
