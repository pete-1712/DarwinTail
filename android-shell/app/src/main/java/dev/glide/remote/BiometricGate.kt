package dev.glide.remote

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/**
 * Hardware-backed biometric step-up challenge signer (zero AndroidX dependencies).
 * - API 28+: uses platform `BiometricPrompt` + Android Keystore ECDSA key to sign a server-issued nonce.
 * - API 26–27: reports capability honestly for device-credential fallback.
 */
object BiometricGate {
    private const val KEY_ALIAS = "glide_remote_bio_ec"
    private const val KEYSTORE = "AndroidKeyStore"

    fun isAvailable(context: Context): Boolean {
        val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        return km?.isDeviceSecure == true && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
    }

    fun requestSignedChallenge(
        activity: Activity,
        nonce: String,
        title: String,
        subtitle: String,
        onResult: (String) -> Unit
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            onResult(errorJson("fallback_required", "BiometricPrompt requires Android 9+ (API 28)."))
            return
        }
        val km = activity.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        if (km?.isDeviceSecure != true) {
            onResult(errorJson("not_enrolled", "Enable device lock screen/biometrics first."))
            return
        }
        val sig = try {
            val ks = KeyStore.getInstance(KEYSTORE).apply { load(null) }
            if (!ks.containsAlias(KEY_ALIAS)) {
                generateSigningKey()
            }
            val priv = ks.getKey(KEY_ALIAS, null) as java.security.PrivateKey
            Signature.getInstance("SHA256withECDSA").apply { initSign(priv) }
        } catch (e: Exception) {
            onResult(errorJson("keystore_error", e.message ?: "Keystore unavailable."))
            return
        }

        val prompt = BiometricPrompt.Builder(activity)
            .setTitle(title.ifBlank { "Confirm Mac Action" })
            .setSubtitle(subtitle.ifBlank { "Authenticate to sign remote challenge" })
            .setNegativeButton("Cancel", activity.mainExecutor) { _, _ ->
                onResult(errorJson("cancelled", "Authentication cancelled."))
            }
            .build()

        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                try {
                    val signer = result.cryptoObject?.signature ?: sig
                    signer.update(nonce.toByteArray(Charsets.UTF_8))
                    val signedBytes = signer.sign()
                    val ks = KeyStore.getInstance(KEYSTORE).apply { load(null) }
                    val pubBytes = ks.getCertificate(KEY_ALIAS)?.publicKey?.encoded
                    val payload = JSONObject().apply {
                        put("ok", true)
                        put("nonce", nonce)
                        put("signature", Base64.encodeToString(signedBytes, Base64.NO_WRAP))
                        if (pubBytes != null) {
                            put("publicKey", Base64.encodeToString(pubBytes, Base64.NO_WRAP))
                        }
                    }
                    onResult(payload.toString())
                } catch (e: Exception) {
                    onResult(errorJson("sign_failed", e.message ?: "Failed to sign nonce."))
                }
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                onResult(errorJson("auth_error_$errorCode", errString.toString()))
            }

            override fun onAuthenticationFailed() {
                // Keep prompt open for retry.
            }
        }

        prompt.authenticate(
            BiometricPrompt.CryptoObject(sig),
            CancellationSignal(),
            activity.mainExecutor,
            callback
        )
    }

    private fun generateSigningKey() {
        val kpg = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_SIGN
        )
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setUserAuthenticationRequired(true)
            .build()
        kpg.initialize(spec)
        kpg.generateKeyPair()
    }

    private fun errorJson(code: String, message: String): String =
        JSONObject().apply {
            put("ok", false)
            put("code", code)
            put("error", message)
        }.toString()
}
