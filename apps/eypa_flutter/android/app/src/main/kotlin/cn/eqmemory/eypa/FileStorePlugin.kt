package cn.eqmemory.eypa

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import android.os.Handler
import android.os.Looper
import java.io.OutputStream
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/** System document picker plus bounded, serialized writes. No broad storage permission. */
class FileStorePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {
    private data class Document(val uri: Uri, val stream: OutputStream)
    private val documents = ConcurrentHashMap<String, Document>()
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var activityBinding: ActivityPluginBinding? = null
    private var selection: MethodChannel.Result? = null
    @Volatile private var attached = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "cn.eqmemory.eypa/files")
        channel.setMethodCallHandler(this)
        attached = true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "create") { create(call, result); return }
        if (call.method !in listOf("write", "finish", "abort")) { result.notImplemented(); return }
        executor.execute {
            try {
                val id = requireNotNull(call.argument<String>("id"))
                val document = documents[id]
                if (call.method != "abort") requireNotNull(document)
                when (call.method) {
                    "write" -> {
                        val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                        require(bytes.size <= 64 * 1024)
                        document!!.stream.write(bytes)
                    }
                    "finish" -> { document!!.stream.close(); documents.remove(id) }
                    "abort" -> remove(id)
                }
                main.post { if (attached) result.success(null) }
            } catch (_: Exception) {
                main.post { if (attached) result.error("file_store", "无法写入所选文件", null) }
            }
        }
    }

    @Suppress("DEPRECATION") // Flutter's ActivityPluginBinding routes this result to the plugin.
    private fun create(call: MethodCall, result: MethodChannel.Result) {
        val activity = activityBinding?.activity
        val name = call.argument<String>("name")
        if (activity == null || name.isNullOrBlank() || name.length > 180 ||
            name.any { it == '/' || it == '\\' || it.code < 32 }) {
            result.error("file_store", "无法打开文件保存位置", null); return
        }
        if (selection != null || documents.isNotEmpty()) {
            result.error("file_store", "已有文件正在保存", null); return
        }
        val extension = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "application/octet-stream"
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
            putExtra(Intent.EXTRA_TITLE, name)
        }
        selection = result
        try { activity.startActivityForResult(intent, REQUEST_CREATE) }
        catch (_: Exception) { selection = null; result.error("file_store", "无法打开文件保存位置", null) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CREATE) return false
        val result = selection ?: return true
        selection = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { result.success(null); return true }
        executor.execute {
            try {
                check(attached)
                val stream = context.contentResolver.openOutputStream(uri, "w")
                    ?: throw IllegalStateException("No output stream")
                val id = UUID.randomUUID().toString()
                documents[id] = Document(uri, stream)
                main.post { if (attached) result.success(id) }
            } catch (_: Exception) {
                main.post { if (attached) result.error("file_store", "无法创建文件", null) }
            }
        }
        return true
    }

    private fun remove(id: String) {
        val document = documents.remove(id) ?: return
        try { document.stream.close() }
        finally { DocumentsContract.deleteDocument(context.contentResolver, document.uri) }
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() = detachActivity()
    override fun onDetachedFromActivity() = detachActivity()
    private fun detachActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        selection?.error("file_store", "文件选择已取消", null)
        selection = null
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attached = false
        channel.setMethodCallHandler(null)
        detachActivity()
        executor.execute {
            for (id in documents.keys.toList()) {
                try { remove(id) } catch (_: Exception) { /* The engine has detached. */ }
            }
        }
        executor.shutdown()
    }
    private companion object { const val REQUEST_CREATE = 0x4559 }
}
