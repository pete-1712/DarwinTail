package dev.glide.remote

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Thin Kotlin WebView shell for Glide RemotePWA (Stage 2 Option 1).
 * Reuses Chromium WebCodecs (hardware MediaCodec), tile-diff canvas, hints, and SafetyGate UI.
 * Adds only native bridges unavailable to browsers:
 *  - Hardware Volume-key long-press PTT -> window.glidePTT(true/false)
 *  - vnc:// Intent interceptor -> gujjwal00/avnc (zero embedded RFB code)
 *  - Endpoint auto-probe (USB adb reverse 127.0.0.1:7842/healthz -> Tailscale HTTPS)
 *  - Back gesture -> window.glideBack(), FLAG_KEEP_SCREEN_ON, Bluetooth keyboard pass-through
 */
class MainActivity : Activity() {
    companion object {
        private const val PREFS_NAME = "glide_remote_prefs"
        private const val KEY_TAILSCALE_URL = "tailscale_url"
        private const val DEFAULT_TAILSCALE_URL = ""
        private const val URL_HINT = "https://<mac-name>.<tailnet>.ts.net"
        private const val USB_LOCAL_BASE = "http://127.0.0.1:7842"
        private const val AVNC_PACKAGE = "com.gaurav.avnc"
        private const val REQ_AUDIO = 1001
        private const val VOL_PTT_HOLD_MS = 220L
        private const val RETRY_INITIAL_MS = 1000L
        private const val RETRY_MAX_MS = 8000L
    }

    private lateinit var webView: WebView
    private lateinit var statusBanner: LinearLayout
    private lateinit var statusText: TextView
    private lateinit var connectivityManager: ConnectivityManager
    private lateinit var profileStore: HostProfileStore
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val probeInFlight = AtomicBoolean(false)
    private var pendingAudioPermission: PermissionRequest? = null
    @Volatile private var activeEndpoint: String = DEFAULT_TAILSCALE_URL
    @Volatile private var lastTrustedUrl: String = ""
    private var endpointDialog: AlertDialog? = null

    // Non-blocking reconnect backoff state
    private var mainFrameError = false
    private var retryDelayMs = RETRY_INITIAL_MS
    private val retryRunnable = Runnable {
        if (!isFinishing && !isDestroyed) probeAndLoadEndpoint(manual = false)
    }
    private val cellDebounceRunnable = Runnable {
        if (!isFinishing && !isDestroyed && (mainFrameError || statusBanner.visibility == View.VISIBLE)) {
            cancelScheduledRetry()
            retryDelayMs = RETRY_INITIAL_MS
            probeAndLoadEndpoint(manual = false)
        }
    }

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            onNetworkChanged(network)
        }

        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
            onNetworkChanged(network, caps)
        }

        override fun onLost(network: Network) {
            mainHandler.post { if (!isFinishing && !isDestroyed) reprobeIfEndpointChanged() }
        }
    }

    // Volume-key long-press PTT state
    private var volKeyDown = false
    private var volPttActive = false
    private var volKeyCode = KeyEvent.KEYCODE_UNKNOWN
    private val volPttRunnable = Runnable {
        if (volKeyDown && !volPttActive) {
            volPttActive = true
            dispatchPTT(true)
        }
    }

    private var backCallback: OnBackInvokedCallback? = null

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.decorView.setBackgroundColor(Color.parseColor("#0f0f0e"))

        webView = WebView(this).apply {
            setBackgroundColor(Color.parseColor("#0f0f0e"))
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.mediaPlaybackRequiresUserGesture = false
            settings.setSupportZoom(false)
            settings.builtInZoomControls = false
            settings.displayZoomControls = false
            settings.userAgentString = settings.userAgentString + " GlideAndroidShell/0.2"
            addJavascriptInterface(NativeBridge(), "GlideAndroid")
            webViewClient = GlideWebViewClient()
            webChromeClient = GlideWebChromeClient()
        }
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#0f0f0e"))
            addView(webView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
            addView(buildStatusBanner())
        }
        setContentView(root)
        enableImmersiveBars()

        connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        profileStore = HostProfileStore(this)
        registerNetworkRetryCallback()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val cb = OnBackInvokedCallback { handleBackGesture() }
            backCallback = cb
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, cb)
        }

        probeAndLoadEndpoint(manual = true)
    }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value.toFloat(), resources.displayMetrics).toInt()

    private fun buildStatusBanner(): LinearLayout {
        statusText = TextView(this).apply {
            text = "Waiting for Mac…"
            setTextColor(Color.parseColor("#f2f2f0"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            isSingleLine = true
            ellipsize = TextUtils.TruncateAt.END
        }
        val retryBtn = buildBannerAction("Retry", "#6ee7b7") {
            cancelScheduledRetry()
            retryDelayMs = RETRY_INITIAL_MS
            probeAndLoadEndpoint(manual = true)
        }
        val settingsBtn = buildBannerAction("Settings", "#93c5fd") {
            showEndpointDialog()
        }
        statusBanner = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#ee1c1c1b"))
            setPadding(dp(12), dp(6), dp(8), dp(6))
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP)
            addView(statusText, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(retryBtn)
            addView(settingsBtn)
        }
        return statusBanner
    }

    private fun buildBannerAction(label: String, colorHex: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.parseColor(colorHex))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10), dp(6), dp(10), dp(6))
            setOnClickListener { onClick() }
        }
    }

    private fun showBanner(message: String) {
        statusText.text = message
        statusBanner.visibility = View.VISIBLE
    }

    private fun hideBanner() {
        statusBanner.visibility = View.GONE
    }

    private fun cancelScheduledRetry() {
        mainHandler.removeCallbacks(retryRunnable)
    }

    private fun scheduleRetry() {
        cancelScheduledRetry()
        val delay = retryDelayMs
        retryDelayMs = (retryDelayMs * 2L).coerceAtMost(RETRY_MAX_MS)
        showBanner("Waiting for Mac… (${delay / 1000L}s)")
        mainHandler.postDelayed(retryRunnable, delay)
    }

    private fun registerNetworkRetryCallback() {
        val request = NetworkRequest.Builder()
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .addTransportType(NetworkCapabilities.TRANSPORT_VPN)
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .addTransportType(NetworkCapabilities.TRANSPORT_CELLULAR)
            .build()
        try { connectivityManager.registerNetworkCallback(request, networkCallback) } catch (_: Exception) {}
    }

    private fun onNetworkChanged(network: Network, knownCaps: NetworkCapabilities? = null) {
        val caps = knownCaps ?: connectivityManager.getNetworkCapabilities(network) ?: return
        val isCell = caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) &&
            !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
            !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
        val relevant = isCell || caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
        if (!relevant) return
        mainHandler.post {
            if (isCell) {
                mainHandler.removeCallbacks(cellDebounceRunnable)
                mainHandler.postDelayed(cellDebounceRunnable, 800L)
            } else if (!isFinishing && !isDestroyed && (mainFrameError || statusBanner.visibility == View.VISIBLE)) {
                cancelScheduledRetry()
                retryDelayMs = RETRY_INITIAL_MS
                probeAndLoadEndpoint(manual = false)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (!isFinishing && !isDestroyed && (mainFrameError || statusBanner.visibility == View.VISIBLE)) {
            probeAndLoadEndpoint(manual = false)
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) enableImmersiveBars()
    }

    private fun enableImmersiveBars() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.let { ctrl ->
                ctrl.hide(WindowInsets.Type.navigationBars())
                ctrl.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                )
        }
    }

    private fun savedTailscaleUrl(): String = profileStore.activeTailscaleUrl()

    private fun isTrustedHost(origin: Uri?): Boolean =
        OriginGuard.isTrustedOrigin(origin, profileStore.all(), activeEndpoint)

    private fun isTrustedUrl(url: String?): Boolean =
        OriginGuard.isTrustedOrigin(url, profileStore.all(), activeEndpoint)

    private fun currentWebViewUrl(): String? {
        if (Looper.myLooper() == Looper.getMainLooper()) return webView.url
        var url: String? = null
        val latch = CountDownLatch(1)
        mainHandler.post {
            try { if (!isDestroyed) url = webView.url } finally { latch.countDown() }
        }
        return if (latch.await(250, TimeUnit.MILLISECONDS)) url else lastTrustedUrl
    }

    private fun isBridgeCallerTrusted(): Boolean = isTrustedUrl(currentWebViewUrl())

    private fun runIfTrusted(block: () -> Unit) {
        mainHandler.post {
            if (!isFinishing && !isDestroyed && isTrustedUrl(webView.url)) block()
        }
    }

    private fun loadEndpoint(url: String, clearCookiesFirst: Boolean) {
        if (!clearCookiesFirst) { webView.loadUrl(url); return }
        lastTrustedUrl = ""
        webView.clearCache(true)
        CookieManager.getInstance().removeAllCookies { mainHandler.post { if (!isFinishing && !isDestroyed) webView.loadUrl(url) } }
    }

    private fun probeAndLoadEndpoint(manual: Boolean = false) {
        if (!manual && !probeInFlight.compareAndSet(false, true)) return
        if (manual) probeInFlight.set(true)
        val tsUrl = savedTailscaleUrl()
        ioExecutor.execute {
            try {
                val d = profileStore.resolveBestEndpoint(USB_LOCAL_BASE, tsUrl, fallbackToTailscale = true)
                mainHandler.post {
                    if (isFinishing || isDestroyed) return@post
                    if (d.target.isEmpty()) {
                        if (d.usbHostChanged) CookieManager.getInstance().removeAllCookies(null)
                        activeEndpoint = ""; lastTrustedUrl = ""; cancelScheduledRetry(); showBanner("No Mac endpoint configured")
                        if (manual && endpointDialog?.isShowing != true) showEndpointDialog()
                        return@post
                    }
                    if (d.loginWindow502) {
                        if (d.usbHostChanged) CookieManager.getInstance().removeAllCookies(null)
                        activeEndpoint = d.target; showBanner("Mac at login window — Launch AVNC"); return@post
                    }
                    activeEndpoint = d.target
                    profileStore.activeProfile()?.let { if (d.tsOk) profileStore.markSeen(it.id) }
                    if (manual) Toast.makeText(this, if (d.usbOk) "USB adb reverse" else "Tailscale HTTPS", Toast.LENGTH_SHORT).show()
                    loadEndpoint(d.target, d.usbHostChanged)
                }
            } finally { probeInFlight.set(false) }
        }
    }

    private fun reprobeIfEndpointChanged() {
        if (!probeInFlight.compareAndSet(false, true)) return
        val tsUrl = savedTailscaleUrl(); val curUrl = webView.url
        ioExecutor.execute {
            try {
                val d = profileStore.resolveBestEndpoint(USB_LOCAL_BASE, tsUrl, fallbackToTailscale = false)
                mainHandler.post {
                    if (isFinishing || isDestroyed) return@post
                    if (d.loginWindow502 || d.target.isEmpty()) {
                        if (d.usbHostChanged) CookieManager.getInstance().removeAllCookies(null)
                        showBanner(if (d.loginWindow502) "Mac at login window — Launch AVNC" else "Mac unreachable — retrying…")
                        return@post
                    }
                    val needsNav = !profileStore.sameOrigin(curUrl, d.target)
                    activeEndpoint = d.target
                    if (needsNav || d.usbHostChanged) {
                        retryDelayMs = RETRY_INITIAL_MS; hideBanner()
                        Toast.makeText(this, if (d.usbOk) "Switched to USB" else "Switched to Tailscale", Toast.LENGTH_SHORT).show()
                        loadEndpoint(d.target, d.usbHostChanged)
                    } else if (mainFrameError) { mainFrameError = false; webView.reload() }
                }
            } finally { probeInFlight.set(false) }
        }
    }

    private fun launchVNC(uri: Uri) {
        if (!OriginGuard.isValidVncUri(uri)) return
        val intent = Intent(Intent.ACTION_VIEW, uri).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        try { startActivity(Intent(intent).apply { setPackage(AVNC_PACKAGE) }); return } catch (_: ActivityNotFoundException) {}
        try {
            startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            val host = uri.host ?: savedTailscaleUrl().takeIf { it.isNotEmpty() }?.let { Uri.parse(it).host } ?: "mac"
            (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager)
                .setPrimaryClip(ClipData.newPlainText("Mac VNC Host", "$host:5900"))
            Toast.makeText(this, "Install AVNC (gujjwal00/avnc). Copied $host:5900", Toast.LENGTH_LONG).show()
        }
    }

    private fun dispatchPTT(active: Boolean) {
        mainHandler.post {
            webView.evaluateJavascript("window.glidePTT && window.glidePTT($active);", null)
        }
    }

    private fun handleBackGesture() {
        webView.evaluateJavascript("(window.glideBack ? window.glideBack() : false)") { result ->
            if (result != "true") {
                if (webView.canGoBack()) webView.goBack() else moveTaskToBack(true)
            }
        }
    }

    @Deprecated("Fallback for Android < 13")
    override fun onBackPressed() {
        handleBackGesture()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        // Hardware Volume Up/Down long-press PTT; short press keeps system volume behavior.
        if (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                if (event.repeatCount == 0 && !volKeyDown) {
                    volKeyDown = true
                    volKeyCode = code
                    mainHandler.postDelayed(volPttRunnable, VOL_PTT_HOLD_MS)
                }
                return if (volPttActive) true else super.dispatchKeyEvent(event)
            } else if (event.action == KeyEvent.ACTION_UP && code == volKeyCode) {
                mainHandler.removeCallbacks(volPttRunnable)
                val wasPtt = volPttActive
                volKeyDown = false
                volPttActive = false
                volKeyCode = KeyEvent.KEYCODE_UNKNOWN
                if (wasPtt) {
                    dispatchPTT(false)
                    return true
                }
                return super.dispatchKeyEvent(event)
            }
        }
        // Pass Bluetooth keyboard chords (Meta/Alt/Ctrl) and Escape directly to WebView across OEMs.
        if (event.isMetaPressed || event.isAltPressed || event.isCtrlPressed || code == KeyEvent.KEYCODE_ESCAPE) {
            return webView.dispatchKeyEvent(event)
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_AUDIO) {
            val req = pendingAudioPermission; pendingAudioPermission = null
            if (req != null) {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted && isTrustedHost(req.origin)) req.grant(arrayOf(PermissionRequest.RESOURCE_AUDIO_CAPTURE)) else req.deny()
            }
        }
    }

    private fun showEndpointDialog() {
        if (endpointDialog?.isShowing == true) return
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(8), dp(16), 0) }
        val input = EditText(this).apply {
            inputType = InputType.TYPE_TEXT_VARIATION_URI; setText(savedTailscaleUrl())
            setTextColor(Color.WHITE); setHintTextColor(Color.GRAY); hint = URL_HINT
        }
        profileStore.all().forEach { p ->
            box.addView(buildBannerAction("${if (p.id == profileStore.activeProfile()?.id) "● " else "○ "}${p.label}", "#e5e7eb") {
                profileStore.selectActive(p.id); endpointDialog?.dismiss(); probeAndLoadEndpoint(manual = true)
            })
        }
        box.addView(input)
        endpointDialog = AlertDialog.Builder(this)
            .setTitle("Glide Host Endpoints")
            .setMessage("Select a Mac or enter Tailscale HTTPS URL:")
            .setView(box)
            .setPositiveButton("Connect") { _, _ ->
                val url = input.text.toString().trim().trimEnd('/')
                if (OriginGuard.isValidEndpointUrl(url)) {
                    profileStore.upsert(url); cancelScheduledRetry(); retryDelayMs = RETRY_INITIAL_MS
                    probeAndLoadEndpoint(manual = true)
                } else Toast.makeText(this, "Must use https:// (Tailscale) or http://127.0.0.1:7842", Toast.LENGTH_LONG).show()
            }
            .setNeutralButton("Retry") { _, _ -> cancelScheduledRetry(); retryDelayMs = RETRY_INITIAL_MS; probeAndLoadEndpoint(manual = true) }
            .setNegativeButton("Cancel", null)
            .setOnDismissListener { endpointDialog = null }
            .show()
    }

    override fun onDestroy() {
        endpointDialog?.dismiss()
        endpointDialog = null
        mainHandler.removeCallbacksAndMessages(null)
        try { connectivityManager.unregisterNetworkCallback(networkCallback) } catch (_: Exception) {}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            backCallback?.let { onBackInvokedDispatcher.unregisterOnBackInvokedCallback(it) }
        }
        ioExecutor.shutdownNow()
        webView.destroy()
        super.onDestroy()
    }

    private inner class NativeBridge {
        @JavascriptInterface
        fun openSettings() = runIfTrusted { showEndpointDialog() }

        @JavascriptInterface
        fun openVNC(url: String) = runIfTrusted {
            val uri = Uri.parse(url)
            if (OriginGuard.isValidVncUri(uri)) launchVNC(uri)
        }

        @JavascriptInterface
        fun getEndpoint(): String = if (isBridgeCallerTrusted()) activeEndpoint else ""

        @JavascriptInterface
        fun reprobeEndpoint() = runIfTrusted { reprobeIfEndpointChanged() }

        @JavascriptInterface
        fun getProfiles(): String = if (isBridgeCallerTrusted()) profileStore.toJsonArrayString() else "[]"

        @JavascriptInterface
        fun switchMac(id: String) = runIfTrusted {
            if (profileStore.selectActive(id) != null) probeAndLoadEndpoint(manual = true)
        }

        @JavascriptInterface
        fun hasBiometric(): Boolean = isBridgeCallerTrusted() && BiometricGate.isAvailable(this@MainActivity)

        @JavascriptInterface
        fun requestBiometric(nonce: String, title: String, subtitle: String) = runIfTrusted {
            BiometricGate.requestSignedChallenge(this@MainActivity, nonce, title, subtitle) { json ->
                mainHandler.post { webView.evaluateJavascript("window.glideBioResult && window.glideBioResult($json);", null) }
            }
        }
    }

    private inner class GlideWebViewClient : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
            val uri = request?.url ?: return true
            if (uri.scheme.equals("vnc", ignoreCase = true)) {
                if (OriginGuard.isValidVncUri(uri)) launchVNC(uri)
                return true
            }
            return !isTrustedHost(uri)
        }

        override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
            mainFrameError = false
            lastTrustedUrl = if (isTrustedUrl(url)) url.orEmpty() else ""
            cancelScheduledRetry()
        }

        override fun onPageFinished(view: WebView?, url: String?) {
            if (!mainFrameError && !url.isNullOrEmpty() && url != "about:blank") {
                if (isTrustedUrl(url)) {
                    lastTrustedUrl = url
                    profileStore.originOf(url)?.let { activeEndpoint = it }
                    retryDelayMs = RETRY_INITIAL_MS
                    hideBanner()
                } else {
                    lastTrustedUrl = ""
                }
            }
        }

        override fun onReceivedError(view: WebView?, request: WebResourceRequest?, error: WebResourceError?) {
            if (request?.isForMainFrame == true) { mainFrameError = true; scheduleRetry() }
        }
    }

    private inner class GlideWebChromeClient : WebChromeClient() {
        override fun onPermissionRequest(request: PermissionRequest) {
            val wantsAudio = request.resources.contains(PermissionRequest.RESOURCE_AUDIO_CAPTURE)
            if (!wantsAudio || !isTrustedHost(request.origin)) {
                request.deny()
                return
            }
            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                request.grant(arrayOf(PermissionRequest.RESOURCE_AUDIO_CAPTURE))
            } else {
                pendingAudioPermission = request
                requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_AUDIO)
            }
        }
    }
}
