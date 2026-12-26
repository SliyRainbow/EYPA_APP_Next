package cn.eqmemory.eypa

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Bridges Flutter media playback metadata and transport controls to Android's
 * [MediaPlaybackService] (`MediaSession` + foreground `MediaStyle` notification).
 */
class MediaSessionPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private var appContext: Context? = null
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "cn.eqmemory.eypa/media_session").also {
            it.setMethodCallHandler(this)
        }
        MediaPlaybackService.commandSink = { cmd ->
            main.post {
                channel?.invokeMethod("onCommand", cmd)
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        MediaPlaybackService.commandSink = null
        appContext?.let { MediaPlaybackService.deactivate(it) }
        channel?.setMethodCallHandler(null)
        channel = null
        appContext = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext
        if (ctx == null) {
            result.success(null)
            return
        }
        when (call.method) {
            "updateMetadata" -> {
                val assetId = call.argument<String>("assetId") ?: "eypa-media"
                val title = call.argument<String>("title") ?: "EYPA"
                val artist = call.argument<String>("artist") ?: ""
                val album = call.argument<String>("album") ?: ""
                val durationMs = (call.argument<Number>("durationMs")?.toLong()) ?: 0L
                val artwork = call.argument<ByteArray>("artwork")
                val canPrev = call.argument<Boolean>("canSkipPrevious") ?: false
                val canNext = call.argument<Boolean>("canSkipNext") ?: false
                MediaPlaybackService.updateMetadata(
                    context = ctx,
                    assetId = assetId,
                    title = title,
                    artist = artist,
                    album = album,
                    durationMs = durationMs,
                    artworkBytes = artwork,
                    canPrev = canPrev,
                    canNext = canNext
                )
                result.success(null)
            }
            "updatePlaybackState" -> {
                val playing = call.argument<Boolean>("playing") ?: false
                val buffering = call.argument<Boolean>("buffering") ?: false
                val positionMs = (call.argument<Number>("positionMs")?.toLong()) ?: 0L
                val durationMs = (call.argument<Number>("durationMs")?.toLong()) ?: 0L
                MediaPlaybackService.updatePlaybackState(
                    context = ctx,
                    playing = playing,
                    buffering = buffering,
                    posMs = positionMs,
                    durMs = durationMs
                )
                result.success(null)
            }
            "deactivate" -> {
                MediaPlaybackService.deactivate(ctx)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
