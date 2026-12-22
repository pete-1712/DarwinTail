package dev.glide.remote

import android.content.Context
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

data class MacProfile(
    val id: String,
    val label: String,
    val tailscaleUrl: String,
    val vncHost: String = "",
    val lastSeenMs: Long = 0L,
    val isDefault: Boolean = false
)

data class HealthProbeResult(
    val code: Int,
    val ok: Boolean,
    val loginWindow502: Boolean = false,
    val hostId: String = ""
)

data class EndpointDecision(
    val target: String,
    val usbOk: Boolean,
    val tsOk: Boolean,
    val loginWindow502: Boolean,
    val usbHostChanged: Boolean
)

/**
 * Multi-Mac profile persistence, legacy single-URL migration, host allowlist helper,
 * `/healthz` + HTTP 502 login-window probing, and USB 127.0.0.1:7842 `hostId` isolation.
 * Extracted from MainActivity.kt to stay comfortably under verify_stage2.py's 550-LOC gate.
 */
class HostProfileStore(private val context: Context) {
    companion object {
        const val PREFS_NAME = "glide_remote_prefs"
        const val KEY_TAILSCALE_URL = "tailscale_url"
        private const val KEY_PROFILES_JSON = "mac_profiles_json"
        private const val KEY_ACTIVE_ID = "active_mac_profile_id"
        private const val KEY_LAST_USB_HOST_ID = "last_usb_host_id"
    }

    private val prefs get() = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun all(): List<MacProfile> {
        val raw = prefs.getString(KEY_PROFILES_JSON, null)
        if (!raw.isNullOrBlank()) {
            return try {
                val arr = JSONArray(raw)
                buildList {
                    for (i in 0 until arr.length()) {
                        val o = arr.getJSONObject(i)
                        val url = o.optString("tailscaleUrl").trim().trimEnd('/')
                        if (url.isNotEmpty()) {
                            add(
                                MacProfile(
                                    id = o.optString("id", UUID.randomUUID().toString()),
                                    label = o.optString("label", hostLabelFromUrl(url)),
                                    tailscaleUrl = url,
                                    vncHost = o.optString("vncHost", Uri.parse(url).host.orEmpty()),
                                    lastSeenMs = o.optLong("lastSeenMs", 0L),
                                    isDefault = o.optBoolean("isDefault", false)
                                )
                            )
                        }
                    }
                }
            } catch (_: Exception) {
                emptyList()
            }
        }
        // One-time migration from legacy single tailscale_url key.
        val legacy = prefs.getString(KEY_TAILSCALE_URL, "").orEmpty().trim().trimEnd('/')
        if (legacy.isNotEmpty()) {
            val migrated = MacProfile(
                id = "default",
                label = hostLabelFromUrl(legacy),
                tailscaleUrl = legacy,
                vncHost = Uri.parse(legacy).host.orEmpty(),
                isDefault = true
            )
            saveAll(listOf(migrated), migrated.id)
            return listOf(migrated)
        }
        return emptyList()
    }

    fun activeProfile(): MacProfile? {
        val list = all()
        if (list.isEmpty()) return null
        val activeId = prefs.getString(KEY_ACTIVE_ID, null)
        return list.firstOrNull { it.id == activeId }
            ?: list.firstOrNull { it.isDefault }
            ?: list.first()
    }

    fun activeTailscaleUrl(): String =
        activeProfile()?.tailscaleUrl ?: prefs.getString(KEY_TAILSCALE_URL, "").orEmpty().trim().trimEnd('/')

    fun trustedHosts(): Set<String> = buildSet {
        add("127.0.0.1")
        add("localhost")
        for (p in all()) {
            Uri.parse(p.tailscaleUrl).host?.lowercase()?.let { add(it) }
        }
        prefs.getString(KEY_TAILSCALE_URL, null)?.let {
            Uri.parse(it).host?.lowercase()?.let { h -> add(h) }
        }
    }

    fun upsert(urlRaw: String, labelRaw: String = ""): MacProfile {
        val url = urlRaw.trim().trimEnd('/')
        val list = all().toMutableList()
        val existingIdx = list.indexOfFirst { it.tailscaleUrl.equals(url, ignoreCase = true) }
        val profile = if (existingIdx >= 0) {
            val prev = list[existingIdx]
            prev.copy(
                label = labelRaw.trim().ifEmpty { prev.label },
                vncHost = Uri.parse(url).host.orEmpty()
            ).also { list[existingIdx] = it }
        } else {
            MacProfile(
                id = UUID.randomUUID().toString().take(8),
                label = labelRaw.trim().ifEmpty { hostLabelFromUrl(url) },
                tailscaleUrl = url,
                vncHost = Uri.parse(url).host.orEmpty(),
                isDefault = list.isEmpty()
            ).also { list.add(it) }
        }
        saveAll(list, profile.id)
        prefs.edit().putString(KEY_TAILSCALE_URL, profile.tailscaleUrl).apply()
        return profile
    }

    fun selectActive(id: String): MacProfile? {
        val list = all()
        val target = list.firstOrNull { it.id == id } ?: return null
        prefs.edit()
            .putString(KEY_ACTIVE_ID, target.id)
            .putString(KEY_TAILSCALE_URL, target.tailscaleUrl)
            .apply()
        return target
    }

    fun markSeen(id: String) {
        val list = all().map { if (it.id == id) it.copy(lastSeenMs = System.currentTimeMillis()) else it }
        saveAll(list, prefs.getString(KEY_ACTIVE_ID, null))
    }

    /**
     * Returns true when a USB-forwarded 127.0.0.1:7842 hostId differs from the previously cached one,
     * signaling MainActivity to clear WebView cookies/cache so sessions never collide across Macs.
     */
    fun didUSBHostChange(hostId: String): Boolean {
        if (hostId.isBlank()) return false
        val prev = prefs.getString(KEY_LAST_USB_HOST_ID, null)
        prefs.edit().putString(KEY_LAST_USB_HOST_ID, hostId).apply()
        return !prev.isNullOrBlank() && prev != hostId
    }

    fun toJsonArrayString(): String {
        val arr = JSONArray()
        val activeId = activeProfile()?.id
        for (p in all()) {
            arr.put(
                JSONObject().apply {
                    put("id", p.id)
                    put("label", p.label)
                    put("tailscaleUrl", p.tailscaleUrl)
                    put("vncHost", p.vncHost)
                    put("lastSeenMs", p.lastSeenMs)
                    put("active", p.id == activeId)
                }
            )
        }
        return arr.toString()
    }

    fun resolveBestEndpoint(usbBase: String, tailscaleUrl: String, fallbackToTailscale: Boolean): EndpointDecision {
        val usbProbe = probeHealthz(usbBase)
        val usbHostChanged = usbProbe.ok && didUSBHostChange(fetchHostId(usbBase))
        val tsProbe = if (!usbProbe.ok && tailscaleUrl.isNotEmpty()) probeHealthz(tailscaleUrl) else null
        val target = when {
            usbProbe.ok -> usbBase
            tsProbe?.ok == true -> tailscaleUrl
            fallbackToTailscale && tailscaleUrl.isNotEmpty() -> tailscaleUrl
            else -> ""
        }
        return EndpointDecision(target, usbProbe.ok, tsProbe?.ok == true, tsProbe?.loginWindow502 == true, usbHostChanged)
    }

    fun originOf(url: String?): String? {
        if (url.isNullOrBlank() || url == "about:blank") return null
        return try {
            val u = Uri.parse(url)
            if (u.scheme.isNullOrEmpty() || u.host.isNullOrEmpty()) null
            else "${u.scheme}://${u.host}" + if (u.port > 0) ":${u.port}" else ""
        } catch (_: Exception) {
            null
        }
    }

    fun sameOrigin(urlA: String?, urlB: String?): Boolean {
        if (urlA.isNullOrBlank() || urlB.isNullOrBlank()) return false
        return try {
            val a = Uri.parse(urlA)
            val b = Uri.parse(urlB)
            val schemeA = a.scheme?.lowercase().orEmpty()
            val schemeB = b.scheme?.lowercase().orEmpty()
            val hostA = a.host?.lowercase().orEmpty()
            val hostB = b.host?.lowercase().orEmpty()
            if (schemeA.isEmpty() || hostA.isEmpty() || schemeA != schemeB || hostA != hostB) return false
            val portA = if (a.port > 0) a.port else if (schemeA == "https") 443 else 80
            val portB = if (b.port > 0) b.port else if (schemeB == "https") 443 else 80
            portA == portB
        } catch (_: Exception) {
            false
        }
    }

    fun probeHealthz(baseUrl: String): HealthProbeResult {
        if (baseUrl.isEmpty()) return HealthProbeResult(0, false)
        val isLocal = baseUrl.contains("127.0.0.1") || baseUrl.contains("localhost")
        // Fast-fail dead USB adb reverse (900 ms), allow TLS + DERP/cellular latency on Tailscale (3500 ms).
        val timeoutMs = if (isLocal) 900 else 3500
        return try {
            val conn = (URL("${baseUrl.trimEnd('/')}/healthz").openConnection() as HttpURLConnection).apply {
                connectTimeout = timeoutMs
                readTimeout = timeoutMs
                requestMethod = "GET"
            }
            val code = conn.responseCode
            val body = if (code in 200..299) conn.inputStream.bufferedReader().use { it.readText() } else ""
            conn.disconnect()
            HealthProbeResult(
                code = code,
                ok = code == 200 && body.contains("ok"),
                loginWindow502 = code == 502
            )
        } catch (_: Exception) {
            HealthProbeResult(0, false)
        }
    }

    fun fetchHostId(baseUrl: String): String {
        if (baseUrl.isEmpty()) return ""
        return try {
            val conn = (URL("${baseUrl.trimEnd('/')}/api/me").openConnection() as HttpURLConnection).apply {
                connectTimeout = 900
                readTimeout = 900
                requestMethod = "GET"
            }
            val body = if (conn.responseCode == 200) conn.inputStream.bufferedReader().use { it.readText() } else ""
            conn.disconnect()
            if (body.isNotEmpty()) JSONObject(body).optString("hostId", "") else ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun saveAll(list: List<MacProfile>, activeId: String?) {
        val arr = JSONArray()
        for (p in list) {
            arr.put(
                JSONObject().apply {
                    put("id", p.id)
                    put("label", p.label)
                    put("tailscaleUrl", p.tailscaleUrl)
                    put("vncHost", p.vncHost)
                    put("lastSeenMs", p.lastSeenMs)
                    put("isDefault", p.isDefault)
                }
            )
        }
        val ed = prefs.edit().putString(KEY_PROFILES_JSON, arr.toString())
        if (!activeId.isNullOrBlank()) ed.putString(KEY_ACTIVE_ID, activeId)
        ed.apply()
    }

    private fun hostLabelFromUrl(url: String): String {
        val host = Uri.parse(url).host.orEmpty()
        return host.substringBefore('.').ifEmpty { "Mac" }
    }
}
