package cn.eqmemory.eypa

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.core.graphics.createBitmap
import androidx.core.graphics.scale
import androidx.exifinterface.media.ExifInterface
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Permission-free system image picker with EXIF rotation normalization,
 * aspect-ratio center cropping (`1:1` avatar / `16:5` banner), and JPEG encoding.
 */
class ImagePickerPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingSlot: String = "avatar"
    @Volatile private var attached = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "cn.eqmemory.eypa/images")
        channel.setMethodCallHandler(this)
        attached = true
    }

    @Suppress("DEPRECATION")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pickImage") {
            result.notImplemented()
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("image_picker", "当前界面无法打开系统相册", null)
            return
        }
        if (pendingResult != null) {
            result.error("image_picker", "已有图片选择正在进行", null)
            return
        }
        pendingSlot = when (call.argument<String>("slot")) {
            "banner" -> "banner"
            "evidence" -> "evidence"
            else -> "avatar"
        }
        pendingResult = result
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("image/jpeg", "image/png", "image/webp"),
            )
        }
        try {
            activity.startActivityForResult(intent, REQUEST_PICK_IMAGE)
        } catch (_: Exception) {
            pendingResult = null
            result.error("image_picker", "无法打开系统相册", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_IMAGE) return false
        val result = pendingResult ?: return true
        val slot = pendingSlot
        pendingResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        executor.execute {
            try {
                check(attached)
                val encoded = decodeAndCompress(uri, slot)
                main.post { if (attached) result.success(encoded) }
            } catch (_: Exception) {
                main.post { if (attached) result.error("image_picker", "无法处理所选图片，请换一张重试", null) }
            }
        }
        return true
    }

    private fun decodeAndCompress(uri: Uri, slot: String): ByteArray {
        val rotation = readExifRotation(uri)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, bounds)
        } ?: throw IllegalStateException("Cannot read image bounds")

        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw IllegalStateException("Invalid image dimensions")
        }

        val maxTargetSide = when (slot) {
            "evidence" -> 2048
            "banner" -> 1600
            else -> 512
        }
        var sampleSize = 1
        while (bounds.outWidth / (sampleSize * 2) >= maxTargetSide &&
            bounds.outHeight / (sampleSize * 2) >= maxTargetSide
        ) {
            sampleSize *= 2
        }

        // Panoramic inputs can have a tiny short edge and an enormous long edge.
        while (bounds.outWidth / sampleSize > 4096 || bounds.outHeight / sampleSize > 4096) {
            sampleSize *= 2
        }
        val decodeOptions = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        var decoded = context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, decodeOptions)
        } ?: throw IllegalStateException("Cannot decode bitmap")

        if (rotation != 0) {
            val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
            val rotated = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
            if (rotated !== decoded) decoded.recycle()
            decoded = rotated
        }

        val srcW = decoded.width
        val srcH = decoded.height
        val cropped: Bitmap
        val outW: Int
        val outH: Int
        if (slot == "evidence") {
            cropped = decoded
            val longEdge = max(srcW, srcH)
            if (longEdge > 2048) {
                val ratio = 2048f / longEdge.toFloat()
                outW = max(1, (srcW * ratio).roundToInt())
                outH = max(1, (srcH * ratio).roundToInt())
            } else {
                outW = srcW
                outH = srcH
            }
        } else {
            val targetAspect = if (slot == "banner") 16f / 5f else 1f
            val srcAspect = srcW.toFloat() / srcH.toFloat()

            val cropW: Int
            val cropH: Int
            val cropX: Int
            val cropY: Int
            if (srcAspect > targetAspect) {
                cropH = srcH
                cropW = max(1, (srcH * targetAspect).roundToInt()).coerceAtMost(srcW)
                cropX = (srcW - cropW) / 2
                cropY = 0
            } else {
                cropW = srcW
                cropH = max(1, (srcW / targetAspect).roundToInt()).coerceAtMost(srcH)
                cropX = 0
                cropY = (srcH - cropH) / 2
            }

            cropped = if (cropX == 0 && cropY == 0 && cropW == srcW && cropH == srcH) {
                decoded
            } else {
                val slice = Bitmap.createBitmap(decoded, cropX, cropY, cropW, cropH)
                if (slice !== decoded) decoded.recycle()
                slice
            }

            if (slot == "banner") {
                outW = cropW.coerceAtMost(1600)
                outH = max(1, (outW * 5f / 16f).roundToInt())
            } else {
                outW = cropW.coerceAtMost(512)
                outH = outW
            }
        }

        val scaled = if (cropped.width == outW && cropped.height == outH) {
            cropped
        } else {
            val resized = cropped.scale(outW, outH, filter = true)
            if (resized !== cropped) cropped.recycle()
            resized
        }

        val opaque = createBitmap(outW, outH)
        val canvas = Canvas(opaque)
        canvas.drawColor(Color.WHITE)
        canvas.drawBitmap(scaled, 0f, 0f, null)
        scaled.recycle()

        val output = ByteArrayOutputStream()
        if (!opaque.compress(Bitmap.CompressFormat.JPEG, 88, output)) {
            opaque.recycle()
            throw IllegalStateException("JPEG compression failed")
        }
        opaque.recycle()
        return output.toByteArray()
    }

    private fun readExifRotation(uri: Uri): Int {
        return try {
            context.contentResolver.openInputStream(uri)?.use { stream ->
                when (ExifInterface(stream).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                }
            } ?: 0
        } catch (_: Exception) {
            0
        }
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = detachActivity()
    override fun onDetachedFromActivity() = detachActivity()

    private fun detachActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        pendingResult?.error("image_picker", "图片选择已取消", null)
        pendingResult = null
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attached = false
        channel.setMethodCallHandler(null)
        detachActivity()
        executor.shutdown()
    }

    private companion object {
        const val REQUEST_PICK_IMAGE = 0x455A
    }
}
