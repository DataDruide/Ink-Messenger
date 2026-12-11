package com.example.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "shadowspeak/privacy",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecureMode" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(true)
                }
                "clearClipboard" -> {
                    val manager = getSystemService(Context.CLIPBOARD_SERVICE)
                    if (manager is android.content.ClipboardManager) {
                        if (android.os.Build.VERSION.SDK_INT >= 28) {
                            manager.clearPrimaryClip()
                        } else {
                            manager.setPrimaryClip(
                                android.content.ClipData.newPlainText("", "")
                            )
                        }
                    }
                    result.success(true)
                }
                "excludeFromBackup" -> result.success(
                    call.argument<String>("path") != null
                )
                "storeIdentitySeed" -> {
                    val seed = call.argument<String>("seed")
                    if (seed == null) {
                        result.error("invalid_seed", "Missing identity seed", null)
                    } else {
                        try {
                            val prefs = getSharedPreferences(
                                "shadowspeak_secure",
                                Context.MODE_PRIVATE,
                            )
                            val encrypted = encryptIdentitySeed(seed)
                            prefs.edit().putString("identity_seed", encrypted).commit()
                            result.success(seed)
                        } catch (error: Exception) {
                            result.error("keystore_error", error.message, null)
                        }
                    }
                }
                "loadIdentitySeed" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val encrypted = prefs.getString("identity_seed", null)
                        result.success(
                            encrypted?.let { decryptIdentitySeed(it) }
                        )
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "deleteIdentitySeed" -> {
                    val prefs = getSharedPreferences(
                        "shadowspeak_secure",
                        Context.MODE_PRIVATE,
                    )
                    prefs.edit().remove("identity_seed").commit()
                    try {
                        val store = KeyStore.getInstance("AndroidKeyStore")
                        store.load(null)
                        store.deleteEntry("shadowspeak_identity_key")
                    } catch (_: Exception) {
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun identityKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        val existing = keyStore.getKey(
            "shadowspeak_identity_key",
            null,
        ) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore",
        )
        generator.init(
            KeyGenParameterSpec.Builder(
                "shadowspeak_identity_key",
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return generator.generateKey()
    }

    private fun encryptIdentitySeed(seed: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, identityKey())
        val encrypted = cipher.doFinal(seed.toByteArray(Charsets.UTF_8))
        val combined = cipher.iv + encrypted
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptIdentitySeed(encoded: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        if (combined.size < 28) {
            throw IllegalArgumentException("Invalid encrypted identity seed")
        }
        val iv = combined.copyOfRange(0, 12)
        val encrypted = combined.copyOfRange(12, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            identityKey(),
            GCMParameterSpec(128, iv),
        )
        return cipher.doFinal(encrypted).toString(Charsets.UTF_8)
    }
}
