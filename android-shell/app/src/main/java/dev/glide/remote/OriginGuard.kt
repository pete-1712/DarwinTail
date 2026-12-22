package dev.glide.remote

import android.net.Uri
import java.net.URI

/**
 * Pure URL and origin validation helpers for WebView navigation and NativeBridge calls.
 * Enforces exact (scheme, host, port) matching, rejects userInfo authority tricks
 * (e.g. http://127.0.0.1@evil.com), and restricts HTTP strictly to loopback port 7842.
 */
object OriginGuard {
    private const val USB_LOCAL_PORT = 7842

    fun effectivePort(uri: Uri): Int {
        if (uri.port > 0) return uri.port
        return when (uri.scheme?.lowercase()) {
            "https" -> 443
            "http" -> 80
            else -> -1
        }
    }

    fun isLocalLoopbackHost(host: String): Boolean {
        val h = host.lowercase()
        return h == "127.0.0.1" || h == "localhost"
    }

    private fun hasCleanAuthority(uri: Uri): Boolean {
        if (!uri.userInfo.isNullOrEmpty() || uri.encodedUserInfo != null) return false
        val encAuth = uri.encodedAuthority ?: return false
        val lowerAuth = encAuth.lowercase()
        return !lowerAuth.contains('@') &&
            !lowerAuth.contains("%40") &&
            !lowerAuth.contains('\\') &&
            !lowerAuth.contains("%5c")
    }

    private fun parseSafe(raw: String?): Uri? {
        if (raw.isNullOrBlank()) return null
        return try {
            val uri = Uri.parse(raw.trim())
            if (!hasCleanAuthority(uri)) null else uri
        } catch (_: Exception) {
            null
        }
    }

    fun isValidEndpointUrl(raw: String?): Boolean {
        val trimmed = raw?.trim().orEmpty()
        if (trimmed.isEmpty()) return false
        val javaUri = try {
            URI(trimmed)
        } catch (_: Exception) {
            return false
        }
        if (javaUri.rawUserInfo != null) return false
        val uri = parseSafe(trimmed) ?: return false
        val scheme = uri.scheme?.lowercase() ?: return false
        val host = uri.host?.lowercase()?.takeIf { it.isNotEmpty() } ?: return false
        if (host.contains('@')) return false
        return when (scheme) {
            "https" -> true
            "http" -> isLocalLoopbackHost(host) && effectivePort(uri) == USB_LOCAL_PORT
            else -> false
        }
    }

    fun isValidVncUri(uri: Uri?): Boolean {
        if (uri == null) return false
        if (!uri.scheme.equals("vnc", ignoreCase = true)) return false
        return !uri.host?.trim().isNullOrEmpty()
    }

    fun isTrustedOrigin(uri: Uri?, profiles: List<MacProfile>, activeEndpoint: String = ""): Boolean {
        if (uri == null || !hasCleanAuthority(uri)) return false
        val scheme = uri.scheme?.lowercase() ?: return false
        val host = uri.host?.lowercase()?.takeIf { it.isNotEmpty() } ?: return false
        val port = effectivePort(uri)
        if (port <= 0) return false
        if (isLocalLoopbackHost(host)) {
            return scheme == "http" && port == USB_LOCAL_PORT
        }
        if (scheme != "https") return false
        val candidates = buildList {
            for (p in profiles) add(p.tailscaleUrl)
            if (activeEndpoint.isNotEmpty()) add(activeEndpoint)
        }
        return candidates.any { raw ->
            val saved = parseSafe(raw) ?: return@any false
            val sScheme = saved.scheme?.lowercase() ?: return@any false
            val sHost = saved.host?.lowercase() ?: return@any false
            sScheme == "https" && sHost == host && effectivePort(saved) == port
        }
    }

    fun isTrustedOrigin(rawUrl: String?, profiles: List<MacProfile>, activeEndpoint: String = ""): Boolean =
        isTrustedOrigin(parseSafe(rawUrl), profiles, activeEndpoint)
}
