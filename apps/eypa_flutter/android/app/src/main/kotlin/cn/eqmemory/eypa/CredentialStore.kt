package cn.eqmemory.eypa

import android.annotation.SuppressLint
import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Only ciphertext and the public GCM nonce are persisted in private storage. */
@SuppressLint("UseKtx") // Commit's result is required to fail closed on storage errors.
internal class CredentialStore(context: Context) {
    private val preferences = context.getSharedPreferences("eypa_credentials", Context.MODE_PRIVATE)
    private val alias = "eypa.session.v1"
    private val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(): SecretKey {
        (keyStore.getKey(alias, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .setKeySize(256).build())
        }.generateKey()
    }

    fun read(): String? {
        val stored = preferences.getString("sealed_token", null) ?: return null
        require(stored.length <= 32768)
        val bytes = Base64.decode(stored, Base64.NO_WRAP)
        require(bytes.size > 28)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
        cipher.updateAAD(alias.toByteArray(Charsets.UTF_8))
        return cipher.doFinal(bytes.copyOfRange(12, bytes.size)).toString(Charsets.UTF_8).also {
            require(validToken(it))
        }
    }

    fun write(token: String) {
        require(validToken(token))
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD(alias.toByteArray(Charsets.UTF_8))
        val sealed = cipher.iv + cipher.doFinal(token.toByteArray(Charsets.UTF_8))
        check(preferences.edit().putString("sealed_token", Base64.encodeToString(sealed, Base64.NO_WRAP)).commit())
    }

    fun clear() { check(preferences.edit().remove("sealed_token").commit()) }

    // Wire-format validation belongs to the selected backend adapter.
    private fun validToken(token: String): Boolean =
        token.length in 1..4096 && token.none { it.code < 32 || it.code == 127 }
}
