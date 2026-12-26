package cn.eqmemory.eypa

import android.content.Context
import androidx.core.content.edit
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Persists non-sensitive UI display preferences (theme mode, OLED black toggle,
 * and literature reader typography) in app-private SharedPreferences.
 */
class PreferencesPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var context: Context? = null
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(
            binding.binaryMessenger,
            "cn.eqmemory.eypa/preferences"
        ).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val appContext = context
        if (appContext == null) {
            result.error("preferences", "偏好存储未就绪", null)
            return
        }
        val prefs = appContext.getSharedPreferences("eypa_ui_preferences", Context.MODE_PRIVATE)
        when (call.method) {
            "read" -> result.success(prefs.getString("ui_settings_v1", null))
            "write" -> {
                val json = call.argument<String>("json")
                if (json == null || json.length > 16384) {
                    result.error("preferences", "偏好数据无效", null)
                    return
                }
                prefs.edit { putString("ui_settings_v1", json) }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
