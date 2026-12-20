package dev.labs.band_link

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.MethodCall
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Android Keystore holds a non-exportable wrapping key per band. Only sealed
// AuthKey bytes and the random GCM nonce go in the app's no-backup directory.
class AuthKeyStore(private val context: Context) {
    fun handle(call: MethodCall): ByteArray? {
        val slot = requireNotNull(call.argument<String>("slot"))
        require(slot.matches(Regex("[a-f0-9]{64}")))
        val alias = "dev.labs.band_link.authkey.v1.$slot"
        val file = AtomicFile(File(context.noBackupFilesDir, alias))
        val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        when (call.method) {
            "delete" -> {
                if (keys.containsAlias(alias)) keys.deleteEntry(alias)
                file.delete()
                check(!file.baseFile.exists() && !keys.containsAlias(alias))
                return null
            }
            "read" -> {
                if (!file.baseFile.exists()) return null
                val data = file.readFully()
                check(data.size == 44)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, keys.getKey(alias, null), GCMParameterSpec(128, data, 0, 12))
                cipher.updateAAD(alias.toByteArray())
                return cipher.doFinal(data, 12, data.size - 12)
            }
            "write" -> {
                val raw = requireNotNull(call.argument<ByteArray>("value"))
                require(raw.size == 16)
                try {
                    val key = keys.getKey(alias, null) as? SecretKey ?: generate(alias)
                    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                    cipher.init(Cipher.ENCRYPT_MODE, key)
                    cipher.updateAAD(alias.toByteArray())
                    val data = cipher.iv + cipher.doFinal(raw)
                    check(data.size == 44)
                    val stream = file.startWrite()
                    try {
                        stream.write(data)
                        file.finishWrite(stream)
                    } catch (e: Exception) {
                        file.failWrite(stream)
                        throw e
                    }
                } finally { raw.fill(0) }
                return null
            }
            else -> error("Unknown credential operation")
        }
    }

    private fun generate(alias: String): SecretKey {
        val spec = KeyGenParameterSpec.Builder(alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }.generateKey()
    }
}
