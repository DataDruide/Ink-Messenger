package com.example.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import android.os.Build
import android.security.keystore.StrongBoxUnavailableException
import java.security.KeyPairGenerator
import java.security.Signature
import java.security.spec.ECGenParameterSpec

class MainActivity : FlutterActivity() {

    private companion object {
        const val PRIVACY_PREFERENCES = "shadowspeak_secure"
        const val SCREENSHOT_PROTECTION_KEY = "screenshot_protection_enabled"
        const val SCREENSAVER_TIMEOUT_KEY = "screensaver_timeout_seconds"
        const val PANIC_GUARD_KEY = "panic_guard_active"
    
    // ------------------------------------------------------------
    // Hardware-Attestierung (Schritt 2)
    // ------------------------------------------------------------

    private val ATTESTATION_CHANNEL = "com.example.secure/attestation"
    private val KEY_ALIAS = "shadowspeak_device_identity_v1"

    private fun setupAttestationChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ATTESTATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "generateAttestedKey" -> {
                        val challenge = call.argument<String>("challenge")
                        if (challenge == null) {
                            result.error("INVALID_ARG", "challenge fehlt", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(generateAttestedKey(challenge))
                        } catch (e: Exception) {
                            result.error("ATTEST_FAIL", e.localizedMessage, null)
                        }
                    }
                    "signWithAttestedKey" -> {
                        val payload = call.argument<String>("payload")
                        if (payload == null) {
                            result.error("INVALID_ARG", "payload fehlt", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(signWithAttestedKey(payload))
                        } catch (e: Exception) {
                            result.error("SIGN_FAIL", e.localizedMessage, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun generateAttestedKey(challenge: String): Map<String, Any> {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (keyStore.containsAlias(KEY_ALIAS)) {
            keyStore.deleteEntry(KEY_ALIAS)
        }

        val challengeBytes = challenge.toByteArray(Charsets.UTF_8)
        var usedStrongBox = false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val sbSpec = KeyGenParameterSpec.Builder(
                    KEY_ALIAS,
                    KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY
                )
                    .setDigests(KeyProperties.DIGEST_SHA256)
                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                    .setAttestationChallenge(challengeBytes)
                    .setIsStrongBoxBacked(true)
                    .build()
                KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
                    .apply { initialize(sbSpec) }
                    .generateKeyPair()
                usedStrongBox = true
            } catch (e: StrongBoxUnavailableException) {
                // Fallback auf TEE
            } catch (e: Exception) {
                // Andere Fehler – Fallback auf TEE
            }
        }

        if (!usedStrongBox) {
            val teeSpec = KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY
            )
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setAttestationChallenge(challengeBytes)
                .build()
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
                .apply { initialize(teeSpec) }
                .generateKeyPair()
        }

        val chain = keyStore.getCertificateChain(KEY_ALIAS)
            ?: throw IllegalStateException("Keine Zertifikatskette – Attestierung nicht unterstützt?")
        val chainBase64 = chain.map { Base64.encodeToString(it.encoded, Base64.NO_WRAP) }

        val publicKey = keyStore.getCertificate(KEY_ALIAS).publicKey
        val publicKeyBase64 = Base64.encodeToString(publicKey.encoded, Base64.NO_WRAP)

        return mapOf(
            "platform" to "android",
            "publicKey" to publicKeyBase64,
            "attestationChain" to chainBase64,
            "challenge" to challenge,
            "strongBox" to usedStrongBox
        )
    }

    private fun signWithAttestedKey(payload: String): String {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val entry = keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.PrivateKeyEntry
            ?: throw IllegalStateException("Kein attestierter Schlüssel gefunden")

        val signature = Signature.getInstance("SHA256withECDSA")
        signature.initSign(entry.privateKey)
        signature.update(payload.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(signature.sign(), Base64.NO_WRAP)
    }
}

    private val privacyPreferences by lazy {
        getSharedPreferences(PRIVACY_PREFERENCES, Context.MODE_PRIVATE)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        applyEffectiveSecureMode()
    }

    override fun onResume() {
        super.onResume()
        // Der persistente Panic-Zustand wird bei jedem Resume erneut erzwungen.
        applyEffectiveSecureMode()
    }

    private fun applyEffectiveSecureMode() {
        val screenshotProtection = privacyPreferences.getBoolean(
            SCREENSHOT_PROTECTION_KEY,
            true,
        )
        val panicGuard = privacyPreferences.getBoolean(
            PANIC_GUARD_KEY,
            false,
        )

        if (screenshotProtection || panicGuard) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private fun hasValidV3Vault(): Boolean {
        return try {
            val base = noBackupFilesDir.canonicalFile
            val directory = File(base, "epoka_vault").canonicalFile
            val vault = File(directory, "shadow_vault.v3")

            if (directory.parentFile != base ||
                !directory.isDirectory ||
                !vault.isFile ||
                vault.length() < 204L
            ) {
                return false
            }

            val magic = ByteArray(8)
            val read = vault.inputStream().use { input ->
                input.read(magic)
            }

            read == 8 &&
                magic.contentEquals("SHDWV003".toByteArray(Charsets.US_ASCII))
        } catch (_: Exception) {
            false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        setupAttestationChannel(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "shadowspeak/privacy",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "activatePanicGuard" -> {
                    try {
                        // commit() ist absichtlich synchron: erst persistieren,
                        // dann FLAG_SECURE setzen und Erfolg melden.
                        val saved = privacyPreferences.edit()
                            .putBoolean(PANIC_GUARD_KEY, true)
                            .commit()

                        if (!saved) {
                            throw IllegalStateException(
                                "Panic-Guard konnte nicht gespeichert werden."
                            )
                        }

                        runOnUiThread {
                            try {
                                applyEffectiveSecureMode()
                                result.success(true)
                            } catch (error: Exception) {
                                result.error(
                                    "panic_guard_activation",
                                    error.message,
                                    null
                                )
                            }
                        }
                    } catch (error: Exception) {
                        result.error(
                            "panic_guard_storage",
                            error.message,
                            null
                        )
                    }
                }
                "clearPanicGuardAfterVaultSetup" -> {
                    try {
                        if (!hasValidV3Vault()) {
                            throw IllegalStateException(
                                "Kein gültiger neu eingerichteter V3-Tresor gefunden."
                            )
                        }

                        val saved = privacyPreferences.edit()
                            .putBoolean(PANIC_GUARD_KEY, false)
                            .commit()

                        if (!saved) {
                            throw IllegalStateException(
                                "Panic-Guard konnte nicht aufgehoben werden."
                            )
                        }

                        runOnUiThread {
                            try {
                                applyEffectiveSecureMode()
                                result.success(true)
                            } catch (error: Exception) {
                                // Die persistente Einstellung ist bereits
                                // zurückgesetzt; erneute Aktivierung ist fail-closed.
                                privacyPreferences.edit()
                                    .putBoolean(PANIC_GUARD_KEY, true)
                                    .commit()
                                applyEffectiveSecureMode()
                                result.error(
                                    "panic_guard_clear",
                                    error.message,
                                    null
                                )
                            }
                        }
                    } catch (error: Exception) {
                        result.error(
                            "panic_guard_clear",
                            error.message,
                            null
                        )
                    }
                }
                "loadScreensaverTimeout" -> {
                    try {
                        result.success(
                            privacyPreferences.getInt(
                                SCREENSAVER_TIMEOUT_KEY,
                                120,
                            )
                        )
                    } catch (error: Exception) {
                        result.error(
                            "preference_storage_error",
                            "Inaktivitäts-Timeout konnte nicht geladen werden.",
                            error.message,
                        )
                    }
                }
                "storeScreensaverTimeout" -> {
                    val seconds = call.argument<Int>("seconds")
                    if (seconds == null || seconds !in setOf(0, 30, 60, 300, 900)) {
                        result.error(
                            "invalid_preference",
                            "seconds fehlt oder ist ungültig.",
                            null,
                        )
                    } else {
                        try {
                            val saved = privacyPreferences.edit()
                                .putInt(SCREENSAVER_TIMEOUT_KEY, seconds)
                                .commit()
                            result.success(saved)
                        } catch (error: Exception) {
                            result.error(
                                "preference_storage_error",
                                "Inaktivitäts-Timeout konnte nicht gespeichert werden.",
                                error.message,
                            )
                        }
                    }
                }
                "loadScreenshotProtection" -> {
                    result.success(
                        privacyPreferences.getBoolean(
                            SCREENSHOT_PROTECTION_KEY,
                            true,
                        )
                    )
                }
                "storeScreenshotProtection" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    if (enabled == null) {
                        result.error(
                            "invalid_preference",
                            "enabled fehlt oder ist ungültig.",
                            null,
                        )
                    } else {
                        try {
                            val saved = privacyPreferences.edit()
                                .putBoolean(SCREENSHOT_PROTECTION_KEY, enabled)
                                .commit()

                            if (saved) {
                                applyEffectiveSecureMode()
                            }
                            result.success(saved)
                        } catch (error: Exception) {
                            result.error(
                                "preference_storage_error",
                                error.message,
                                null,
                            )
                        }
                    }
                }
                "setSecureMode" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    if (enabled == null) {
                        result.error(
                            "invalid_secure_mode",
                            "enabled fehlt oder ist ungültig.",
                            null,
                        )
                    } else {
                        runOnUiThread {
                            try {
                                // Die normale Benutzereinstellung darf
                                // einen aktiven Panic-Guard nicht überstimmen.
                                applyEffectiveSecureMode()
                                result.success(true)
                            } catch (error: Exception) {
                                result.error(
                                    "secure_mode_error",
                                    error.message,
                                    null,
                                )
                            }
                        }
                    }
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
                "getV3VaultDirectory" -> {
                    try {
                        val base = noBackupFilesDir.canonicalFile
                        val directory = File(base, "epoka_vault")

                        if (!directory.exists() && !directory.mkdirs()) {
                            throw IllegalStateException(
                                "V3-Verzeichnis konnte nicht erstellt werden."
                            )
                        }

                        val canonicalDirectory = directory.canonicalFile

                        if (canonicalDirectory.parentFile != base ||
                            !canonicalDirectory.isDirectory
                        ) {
                            throw IllegalStateException(
                                "V3-Verzeichnis ist ungültig."
                            )
                        }

                        result.success(canonicalDirectory.path)
                    } catch (error: Exception) {
                        result.error(
                            "v3_vault_directory",
                            "V3-Verzeichnis ist nicht verfügbar.",
                            error.message
                        )
                    }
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
                            val decoded = Base64.decode(seed, Base64.DEFAULT)
                            if (decoded.size != 32) {
                                result.error("invalid_seed", "Identity seed must decode to 32 bytes", null)
                                return@setMethodCallHandler
                            }

                            val prefs = getSharedPreferences(
                                "shadowspeak_secure",
                                Context.MODE_PRIVATE,
                            )
                            val encrypted = encryptIdentitySeed(seed)
                            val saved = prefs.edit()
                                .putString("identity_seed", encrypted)
                                .commit()

                            if (saved) {
                                result.success(true)
                            } else {
                                result.error("storage_error", "Could not persist identity seed", null)
                            }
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
                "storeBackendTokens" -> {
                    val tokens = call.argument<String>("tokens")
                    if (tokens.isNullOrBlank()) {
                        result.error("invalid_tokens", "Missing backend tokens", null)
                    } else {
                        try {
                            val prefs = getSharedPreferences(
                                "shadowspeak_secure",
                                Context.MODE_PRIVATE,
                            )
                            val encrypted = encryptValue(
                                tokens,
                                keyForAlias("shadowspeak_backend_tokens_key"),
                            )
                            val saved = prefs.edit()
                                .putString("backend_tokens", encrypted)
                                .commit()
                            if (saved) {
                                result.success(true)
                            } else {
                                result.error("storage_error", "Could not persist backend tokens", null)
                            }
                        } catch (error: Exception) {
                            result.error("keystore_error", error.message, null)
                        }
                    }
                }
                "loadBackendTokens" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val encrypted = prefs.getString("backend_tokens", null)
                        result.success(
                            encrypted?.let {
                                decryptValue(
                                    it,
                                    keyForAlias("shadowspeak_backend_tokens_key"),
                                    "backend tokens",
                                )
                            }
                        )
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "markBackendRefreshPending" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val encrypted = encryptValue(
                            "pending-v1",
                            keyForAlias("shadowspeak_backend_tokens_key"),
                        )
                        val saved = prefs.edit()
                            .putString("backend_refresh_pending", encrypted)
                            .commit()
                        if (saved) {
                            result.success(true)
                        } else {
                            result.error(
                                "storage_error",
                                "Could not persist backend refresh state",
                                null,
                            )
                        }
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "hasPendingBackendRefresh" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val encrypted = prefs.getString(
                            "backend_refresh_pending",
                            null,
                        )
                        val pending = encrypted?.let {
                            decryptValue(
                                it,
                                keyForAlias("shadowspeak_backend_tokens_key"),
                                "backend refresh state",
                            ) == "pending-v1"
                        } ?: false
                        result.success(pending)
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "clearBackendRefreshPending" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val cleared = prefs.edit()
                            .remove("backend_refresh_pending")
                            .commit()
                        if (cleared) {
                            result.success(true)
                        } else {
                            result.error(
                                "storage_error",
                                "Could not clear backend refresh state",
                                null,
                            )
                        }
                    } catch (error: Exception) {
                        result.error("storage_error", error.message, null)
                    }
                }
                "deleteBackendTokens" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val removed = prefs.edit()
                            .remove("backend_tokens")
                            .commit()
                        if (!removed) {
                            result.error("storage_error", "Could not remove backend tokens", null)
                            return@setMethodCallHandler
                        }
                        // Der Keystore-Schlüssel wird auch für den separaten
                        // Refresh-Marker verwendet und darf hier nicht gelöscht werden.
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "deleteBackendSecureStorage" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val removed = prefs.edit()
                            .remove("backend_tokens")
                            .remove("backend_refresh_pending")
                            .commit()

                        if (!removed) {
                            result.error(
                                "storage_error",
                                "Could not remove backend secure data",
                                null,
                            )
                            return@setMethodCallHandler
                        }

                        val keyStore = KeyStore.getInstance("AndroidKeyStore")
                        keyStore.load(null)
                        if (keyStore.containsAlias("shadowspeak_backend_tokens_key")) {
                            keyStore.deleteEntry("shadowspeak_backend_tokens_key")
                        }

                        result.success(true)
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "storeScreenSaverVerifier" -> {
                    val verifier = call.argument<String>("verifier")
                    if (verifier.isNullOrEmpty()) {
                        result.error(
                            "invalid_verifier",
                            "Missing screen saver verifier",
                            null,
                        )
                    } else {
                        try {
                            val prefs = getSharedPreferences(
                                "shadowspeak_secure",
                                Context.MODE_PRIVATE,
                            )
                            val encrypted = encryptScreenSaverVerifier(verifier)
                            result.success(
                                prefs.edit()
                                    .putString("screen_saver_verifier", encrypted)
                                    .commit(),
                            )
                        } catch (error: Exception) {
                            result.error("keystore_error", error.message, null)
                        }
                    }
                }
                "loadScreenSaverVerifier" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val encrypted = prefs.getString("screen_saver_verifier", null)
                        result.success(
                            encrypted?.let { decryptScreenSaverVerifier(it) }
                        )
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "deleteScreenSaverVerifier" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val removed =
                            prefs.edit().remove("screen_saver_verifier").commit()
                        val store = KeyStore.getInstance("AndroidKeyStore")
                        store.load(null)
                        store.deleteEntry("shadowspeak_screensaver_key")
                        result.success(removed)
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                "deleteIdentitySeed" -> {
                    try {
                        val prefs = getSharedPreferences(
                            "shadowspeak_secure",
                            Context.MODE_PRIVATE,
                        )
                        val removed = prefs.edit()
                            .remove("identity_seed")
                            .commit()

                        if (!removed) {
                            result.error("storage_error", "Could not remove identity seed", null)
                            return@setMethodCallHandler
                        }

                        val store = KeyStore.getInstance("AndroidKeyStore")
                        store.load(null)
                        store.deleteEntry("shadowspeak_identity_key")
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("keystore_error", error.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun identityKey(): SecretKey {
        return keyForAlias("shadowspeak_identity_key")
    }

    private fun screenSaverKey(): SecretKey {
        return keyForAlias("shadowspeak_screensaver_key")
    }

    private fun keyForAlias(alias: String): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        val existing = keyStore.getKey(
            alias,
            null,
        ) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore",
        )
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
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
        return decryptValue(encoded, identityKey(), "encrypted identity seed")
    }

    private fun encryptScreenSaverVerifier(verifier: String): String {
        return encryptValue(verifier, screenSaverKey())
    }

    private fun decryptScreenSaverVerifier(encoded: String): String {
        return decryptValue(encoded, screenSaverKey(), "screen saver verifier")
    }

    private fun encryptValue(value: String, key: SecretKey): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(cipher.iv + encrypted, Base64.NO_WRAP)
    }

    private fun decryptValue(encoded: String, key: SecretKey, description: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        if (combined.size < 28) {
            throw IllegalArgumentException("Invalid $description")
        }
        val iv = combined.copyOfRange(0, 12)
        val encrypted = combined.copyOfRange(12, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
        return cipher.doFinal(encrypted).toString(Charsets.UTF_8)
    }
}
