package cn.eqmemory.eypa

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val credentialsExecutor = Executors.newSingleThreadExecutor()
    private var credentialsChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!flutterEngine.plugins.has(FileStorePlugin::class.java)) {
            flutterEngine.plugins.add(FileStorePlugin())
        }
        if (!flutterEngine.plugins.has(SharePlugin::class.java)) {
            flutterEngine.plugins.add(SharePlugin())
        }
        if (!flutterEngine.plugins.has(OAuthPlugin::class.java)) {
            flutterEngine.plugins.add(OAuthPlugin())
        }
        if (!flutterEngine.plugins.has(PreferencesPlugin::class.java)) {
            flutterEngine.plugins.add(PreferencesPlugin())
        }
        if (!flutterEngine.plugins.has(ImagePickerPlugin::class.java)) {
            flutterEngine.plugins.add(ImagePickerPlugin())
        }
        if (!flutterEngine.plugins.has(MediaSessionPlugin::class.java)) {
            flutterEngine.plugins.add(MediaSessionPlugin())
        }
        val store by lazy { CredentialStore(applicationContext) }
        credentialsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cn.eqmemory.eypa/credentials").apply {
            setMethodCallHandler { call, result ->
                if (call.method !in listOf("read", "write", "clear")) {
                    result.notImplemented()
                } else {
                    credentialsExecutor.execute {
                        try {
                            val value = when (call.method) {
                                "read" -> store.read()
                                "write" -> { store.write(call.argument<String>("token") ?: ""); null }
                                else -> { store.clear(); null }
                            }
                            runOnUiThread { result.success(value) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("secure_storage", "安全存储不可用", null) }
                        }
                    }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        credentialsChannel?.setMethodCallHandler(null)
        credentialsChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() { credentialsExecutor.shutdown(); super.onDestroy() }
}
