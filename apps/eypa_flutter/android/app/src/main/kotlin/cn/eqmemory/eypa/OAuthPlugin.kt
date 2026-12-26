package cn.eqmemory.eypa

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.core.net.toUri
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Launches the system browser for OAuth 2.0 PKCE authorization and routes
 * custom-scheme callback intents (`eypa://` or `eypa-dev://`) back to Dart.
 */
class OAuthPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.NewIntentListener {
    private val main = Handler(Looper.getMainLooper())
    private var context: Context? = null
    private var channel: MethodChannel? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingCallback: String? = null
    private var listening = false

    private val scheme: String
        get() = if (context?.packageName?.endsWith(".flutterpreview") == true) "eypa-dev" else "eypa"

    private val redirectUri: String
        get() = "$scheme://oauth/callback"

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "cn.eqmemory.eypa/oauth").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        listening = false
        channel?.setMethodCallHandler(null)
        channel = null
        detachActivity()
        context = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addOnNewIntentListener(this)
        captureIntent(binding.activity.intent, clearData = true)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = detachActivity()
    override fun onDetachedFromActivity() = detachActivity()

    private fun detachActivity() {
        activityBinding?.removeOnNewIntentListener(this)
        activityBinding = null
    }

    override fun onNewIntent(intent: Intent): Boolean {
        return captureIntent(intent, clearData = false)
    }

    private fun captureIntent(intent: Intent?, clearData: Boolean): Boolean {
        if (intent?.action != Intent.ACTION_VIEW) return false
        val uri = intent.data ?: return false
        if (!isValidCallback(uri)) return false
        val encoded = uri.toString()
        if (clearData) {
            intent.data = null
        }
        if (listening && channel != null) {
            main.post { channel?.invokeMethod("onCallback", encoded) }
        } else {
            pendingCallback = encoded
        }
        return true
    }

    private fun isValidCallback(uri: Uri): Boolean {
        val raw = uri.toString()
        return raw.length <= 4096 &&
            uri.scheme == scheme &&
            uri.host == "oauth" &&
            uri.path == "/callback" &&
            uri.userInfo.isNullOrEmpty() &&
            uri.fragment.isNullOrEmpty()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "callbackUri" -> result.success(redirectUri)
            "consumeInitialCallback" -> {
                listening = true
                val initial = pendingCallback
                pendingCallback = null
                result.success(initial)
            }
            "openBrowser" -> openBrowser(call, result)
            else -> result.notImplemented()
        }
    }

    private fun openBrowser(call: MethodCall, result: MethodChannel.Result) {
        val current: Activity? = activityBinding?.activity
        val raw = call.argument<String>("url")
        if (current == null || current.isFinishing || current.isDestroyed ||
            raw.isNullOrBlank() || raw.length > 4096) {
            result.error("oauth_browser", "无法打开系统浏览器", null)
            return
        }
        try {
            val uri = raw.toUri()
            require(
                uri.scheme == "https" &&
                    !uri.host.isNullOrBlank() &&
                    uri.userInfo.isNullOrEmpty() &&
                    uri.fragment.isNullOrEmpty()
            )
            val view = Intent(Intent.ACTION_VIEW, uri).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
            }
            current.startActivity(view)
            result.success(null)
        } catch (_: Exception) {
            result.error("oauth_browser", "未找到可用的系统浏览器", null)
        }
    }
}
