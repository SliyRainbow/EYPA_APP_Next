package cn.eqmemory.eypa

import android.app.Activity
import android.content.Intent
import androidx.core.net.toUri
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Public page links only. The system chooses the target; no delivery is inferred. */
class SharePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "cn.eqmemory.eypa/sharing").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        activity = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivityForConfigChanges() { activity = null }
    override fun onDetachedFromActivity() { activity = null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "shareLink") { result.notImplemented(); return }
        val current = activity
        val link = call.argument<String>("url")
        val title = call.argument<String>("title")
        if (current == null || current.isFinishing || current.isDestroyed ||
            link.isNullOrBlank() || link.length > 8192 || title.isNullOrBlank() || title.length > 600) {
            result.error("sharing", "系统分享暂不可用", null); return
        }
        try {
            val uri = link.toUri()
            require(uri.scheme == "https" && !uri.host.isNullOrBlank() && uri.userInfo.isNullOrEmpty())
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, link)
                putExtra(Intent.EXTRA_TITLE, title)
                putExtra(Intent.EXTRA_SUBJECT, title)
            }
            current.startActivity(Intent.createChooser(send, null))
            result.success(null)
        } catch (_: Exception) {
            result.error("sharing", "系统分享暂不可用", null)
        }
    }
}
