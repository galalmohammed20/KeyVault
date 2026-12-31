package dev.galal.keyvault

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    private val prefs by lazy { getSharedPreferences("device_biometric_wraps", Context.MODE_PRIVATE) }
    private val handler = Handler(Looper.getMainLooper())
    private var bioBusy = false
    private var fileResult: MethodChannel.Result? = null
    private var exportData: ByteArray? = null
    private var clipboardMarker: String? = null
    private val maxBytes = 2 * 1024 * 1024
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Prevent screenshots and recents previews on standard Android implementations.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "dev.keyvault.app/native")
            .setMethodCallHandler { call, result ->
                try {
                    when(call.method) {
                        "directory" -> result.success(filesDir.absolutePath)
                        "openPrivacy" -> {
                            // Fixed HTTPS resource only. No account, token, or vault data in the URL.
                            startActivity(Intent(Intent.ACTION_VIEW,
                                Uri.parse("https://galalmohammed20.github.io/KeyVault/privacy.html")))
                            result.success(true)
                        }
                        "bioHas" -> {
                            val id = id(call)
                            result.success(available() && prefs.contains(id) && keyStore().containsAlias(alias(id)))
                        }
                        "bioEnable" -> enroll(call, result)
                        "bioUnlock" -> unlock(call, result)
                        "bioDisable" -> {
                            check(!bioBusy)
                            deleteWrap(id(call))
                            result.success(true)
                        }
                        "copySecret" -> {
                            val text = call.argument<String>("text") ?: throw IllegalArgumentException()
                            require(text.length <= 1024)
                            copySecret(text)
                            result.success(true)
                        }
                        "pickBackup" -> picker(false, null, result)
                        "exportBackup" -> {
                            val bytes = call.argument<ByteArray>("data") ?: throw IllegalArgumentException()
                            require(bytes.size in 1..maxBytes)
                            val name = call.argument<String>("name") ?: "keyvault-backup.kv"
                            require(name == "keyvault-backup.kv" || Regex("keyvault-backup-[0-9]{8}-[0-9]{6}Z[.]kv").matches(name))
                            picker(true, bytes, result, name)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    // Never return raw errors, secret content or Android filesystem paths.
                    result.error("OP_FAILED", "Operation unavailable or failed", null)
                }
            }
    }

    private fun id(call: MethodCall): String {
        val id = call.argument<String>("id") ?: throw IllegalArgumentException()
        require(Regex("^[A-Za-z0-9_-]{24}$").matches(id))
        return id
    }
    private fun alias(id: String) = "keyvault_bio_v1_$id"
    private fun aad(id: String) = "keyvault-bio-v1|$id".toByteArray(Charsets.UTF_8)
    private fun keyStore() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun available() = BiometricManager.from(this)
        .canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS
    private fun deleteWrap(id: String) {
        // Remove the device-bound key and ciphertext. The password-wrapped vault is unchanged.
        keyStore().deleteEntry(alias(id))
        check(prefs.edit().remove(id).commit())
    }
    private fun newKey(id: String): SecretKey {
        val builder = KeyGenParameterSpec.Builder(alias(id),
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .setUserAuthenticationRequired(true)
        if (Build.VERSION.SDK_INT >= 30) {
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        } else {
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationValidityDurationSeconds(-1)
        }
        if (Build.VERSION.SDK_INT >= 24) builder.setInvalidatedByBiometricEnrollment(true)
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(builder.build())
            generateKey()
        }
    }
    private fun prompt(cipher: Cipher, onSuccess: (Cipher) -> Unit, onError: () -> Unit) {
        check(!bioBusy && available())
        bioBusy = true
        try {
            val callback = object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(auth: BiometricPrompt.AuthenticationResult) {
                    bioBusy = false
                    val authenticated = auth.cryptoObject?.cipher
                    if (authenticated == null) onError() else onSuccess(authenticated)
                }
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    bioBusy = false
                    onError()
                }
            }
            val info = BiometricPrompt.PromptInfo.Builder()
                .setTitle("SitrKey")
                .setSubtitle("Authenticate to use the vault key")
                .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                .setNegativeButtonText("Cancel").build()
            BiometricPrompt(this, ContextCompat.getMainExecutor(this), callback)
                .authenticate(info, BiometricPrompt.CryptoObject(cipher))
        } catch (e: Exception) {
            bioBusy = false
            throw e
        }
    }
    private fun enroll(call: MethodCall, result: MethodChannel.Result) {
        val id = id(call)
        check(!bioBusy && available())
        val data = call.argument<ByteArray>("key") ?: throw IllegalArgumentException()
        require(data.size == 32)
        try {
            // Created only after the Flutter side verifies the master password again.
            deleteWrap(id)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, newKey(id))
            prompt(cipher, { authorized ->
                try {
                    authorized.updateAAD(aad(id))
                    val ciphertext = authorized.doFinal(data)
                    val combined = authorized.iv + ciphertext
                    check(prefs.edit().putString(id, Base64.encodeToString(combined, Base64.NO_WRAP)).commit())
                    result.success(true)
                } catch (_: Exception) {
                    runCatching { deleteWrap(id) }
                    result.error("BIO_FAILED", "Biometric enrollment failed", null)
                } finally { data.fill(0) }
            }, {
                data.fill(0)
                runCatching { deleteWrap(id) }
                result.success(false)
            })
        } catch (e: Exception) {
            data.fill(0)
            runCatching { deleteWrap(id) }
            throw e
        }
    }
    private fun unlock(call: MethodCall, result: MethodChannel.Result) {
        val id = id(call)
        check(!bioBusy && available())
        val wrapped = Base64.decode(prefs.getString(id, null) ?: throw IllegalStateException(), Base64.NO_WRAP)
        require(wrapped.size == 12 + 32 + 16)
        val key = keyStore().getKey(alias(id), null) as? SecretKey ?: throw IllegalStateException()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, wrapped.copyOfRange(0, 12)))
        prompt(cipher, { authorized ->
            var keyBytes: ByteArray? = null
            try {
                authorized.updateAAD(aad(id))
                keyBytes = authorized.doFinal(wrapped.copyOfRange(12, wrapped.size))
                check(keyBytes.size == 32)
                result.success(keyBytes)
            } catch (_: Exception) {
                result.error("BIO_FAILED", "Use the master password", null)
            } finally { keyBytes?.fill(0) }
        }, { result.success(null) })
    }
    private fun copySecret(text: String) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val marker = "KeyVault-" + UUID.randomUUID().toString()
        val clip = ClipData.newPlainText(marker, text)
        if (Build.VERSION.SDK_INT >= 24) {
            clip.description.extras = PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
        }
        clipboard.setPrimaryClip(clip)
        clipboardMarker = marker
        handler.postDelayed({
            runCatching {
                if (clipboardMarker == marker && clipboard.primaryClipDescription?.label?.toString() == marker) {
                    if (Build.VERSION.SDK_INT >= 28) clipboard.clearPrimaryClip()
                    else clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
                    clipboardMarker = null
                }
            }
        }, 30000)
    }
    private fun picker(export: Boolean, data: ByteArray?, result: MethodChannel.Result, name: String = "keyvault-backup.kv") {
        check(fileResult == null)
        val intent = if (export) Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, name)
        } else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        fileResult = result
        exportData = data
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, if (export) 601 else 602)
        } catch (e: Exception) {
            exportData = null
            fileResult = null
            throw e
        }
    }
    @Deprecated("Activity result bridge")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if (requestCode != 601 && requestCode != 602) return
        val result = fileResult ?: return
        val ciphertext = exportData
        exportData = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            fileResult = null
            result.success(if (requestCode == 601) false else null)
            return
        }

        // A cloud document provider may be slow or offline. Never block the UI
        // thread waiting on a selected document; return only after I/O completes.
        // Keep fileResult until the worker finishes to prevent concurrent pickers.
        Thread {
            try {
                val outcome: Any = if (requestCode == 601) {
                    val bytes = ciphertext ?: throw IllegalStateException()
                    contentResolver.openOutputStream(uri, "wt")?.use {
                        it.write(bytes)
                        it.flush()
                    } ?: throw IllegalStateException()
                    true // Provider accepted the write; not proof of remote upload.
                } else {
                    contentResolver.openInputStream(uri)?.use { input ->
                        val out = ByteArrayOutputStream()
                        val chunk = ByteArray(8192)
                        while (true) {
                            val count = input.read(chunk)
                            if (count < 0) break
                            if (out.size() + count > maxBytes) throw IllegalArgumentException()
                            out.write(chunk, 0, count)
                        }
                        out.toByteArray()
                    } ?: throw IllegalStateException()
                }
                handler.post {
                    if (fileResult === result) {
                        fileResult = null
                        result.success(outcome)
                    }
                }
            } catch (_: Exception) {
                handler.post {
                    if (fileResult === result) {
                        fileResult = null
                        result.error("FILE_FAILED", "Could not read/write encrypted backup", null)
                    }
                }
            }
        }.start()
    }
}
