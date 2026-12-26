package cn.eqmemory.eypa

import android.annotation.SuppressLint
import android.os.Handler
import android.os.Looper
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.media.AudioManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.SystemClock

/**
 * Foreground Android system media session + MediaStyle notification keeping
 * audio/video streams alive in the background and routing lock-screen / headset
 * transport controls back to Flutter.
 */
class MediaPlaybackService : Service() {
    companion object {
        private const val CHANNEL_ID = "eypa_media_playback"
        private const val NOTIFICATION_ID = 1042
        private const val ACTION_REFRESH = "cn.eqmemory.eypa.media.REFRESH"
        private const val ACTION_STOP = "cn.eqmemory.eypa.media.STOP"
        private const val ACTION_PLAY = "cn.eqmemory.eypa.media.PLAY"
        private const val ACTION_PAUSE = "cn.eqmemory.eypa.media.PAUSE"
        private const val ACTION_PREV = "cn.eqmemory.eypa.media.PREV"
        private const val ACTION_NEXT = "cn.eqmemory.eypa.media.NEXT"

        @Volatile
        var commandSink: ((String) -> Unit)? = null

        @Volatile
        private var currentAssetId: String = ""
        @Volatile
        private var currentTitle: String = "EYPA"
        @Volatile
        private var currentArtist: String = ""
        @Volatile
        private var currentAlbum: String = ""
        @Volatile
        private var currentDurationMs: Long = 0L
        @Volatile
        private var currentArtwork: Bitmap? = null
        private val main = Handler(Looper.getMainLooper())
        private var artworkRevision = 0L
        // Keep only the latest pending cover while a decode is in progress.
        private val artworkWorker = ThreadPoolExecutor(
            0, 1, 20L, TimeUnit.SECONDS, ArrayBlockingQueue<Runnable>(1),
            ThreadPoolExecutor.DiscardOldestPolicy()
        )
        @Volatile
        private var canSkipPrev: Boolean = false
        @Volatile
        private var canSkipNext: Boolean = false
        @Volatile
        private var isPlaying: Boolean = false
        @Volatile
        private var isBuffering: Boolean = false
        @Volatile
        private var positionMs: Long = 0L
        @Volatile
        private var serviceActive: Boolean = false

        fun updateMetadata(
            context: Context,
            assetId: String,
            title: String,
            artist: String,
            album: String,
            durationMs: Long,
            artworkBytes: ByteArray?,
            canPrev: Boolean,
            canNext: Boolean
        ) {
            val changedAsset = assetId != currentAssetId
            currentAssetId = assetId
            currentTitle = title.ifBlank { "EYPA" }
            currentArtist = artist
            currentAlbum = album
            currentDurationMs = durationMs.coerceAtLeast(0L)
            canSkipPrev = canPrev
            canSkipNext = canNext

            val revision = ++artworkRevision
            if (changedAsset || artworkBytes == null) currentArtwork = null
            if (artworkBytes != null && artworkBytes.isNotEmpty()) {
                artworkWorker.execute {
                    val decoded = decodeBoundedBitmap(artworkBytes)
                    main.post {
                        if (revision == artworkRevision && assetId == currentAssetId) {
                            currentArtwork = decoded
                            if (serviceActive) dispatchRefresh(context, requireForeground = isPlaying)
                        }
                    }
                }
            }

            if (serviceActive || isPlaying) {
                dispatchRefresh(context, requireForeground = isPlaying)
            }
        }

        fun updatePlaybackState(
            context: Context,
            playing: Boolean,
            buffering: Boolean,
            posMs: Long,
            durMs: Long
        ) {
            isPlaying = playing
            isBuffering = buffering
            positionMs = posMs.coerceAtLeast(0L)
            if (durMs > 0L) {
                currentDurationMs = durMs
            }
            if (playing || serviceActive) {
                dispatchRefresh(context, requireForeground = playing)
            }
        }

        fun deactivate(context: Context) {
            isPlaying = false
            isBuffering = false
            currentArtwork = null
            artworkRevision++
            artworkWorker.queue.clear()
            currentAssetId = ""
            if (!serviceActive) return
            try {
                context.startService(Intent(context, MediaPlaybackService::class.java).apply {
                    action = ACTION_STOP
                })
            } catch (_: Exception) {
                val stopIntent = Intent(context, MediaPlaybackService::class.java)
                context.stopService(stopIntent)
            }
        }

        private fun dispatchRefresh(context: Context, requireForeground: Boolean) {
            val intent = Intent(context, MediaPlaybackService::class.java).apply {
                action = ACTION_REFRESH
            }
            try {
                if (requireForeground && !serviceActive) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Exception) {
                // Background start restrictions must never crash the host process.
            }
        }

        private fun decodeBoundedBitmap(bytes: ByteArray): Bitmap? = try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sample = 1
            while (bounds.outWidth / sample > 512 || bounds.outHeight / sample > 512) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        } catch (_: Exception) {
            null
        }
    }

    private var mediaSession: MediaSession? = null
    private var inForeground = false
    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && isPlaying) {
                commandSink?.invoke("pause")
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(noisyReceiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(noisyReceiver, filter)
        }
        serviceActive = true
        ensureNotificationChannel()
        mediaSession = MediaSession(this, "EYPA").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    commandSink?.invoke("play")
                }

                override fun onPause() {
                    commandSink?.invoke("pause")
                }

                override fun onStop() {
                    commandSink?.invoke("stop")
                }

                override fun onSkipToPrevious() {
                    commandSink?.invoke("previous")
                }

                override fun onSkipToNext() {
                    commandSink?.invoke("next")
                }

                override fun onSeekTo(pos: Long) {
                    commandSink?.invoke("seek:${pos.coerceAtLeast(0L)}")
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY -> {
                commandSink?.invoke("play")
                return START_NOT_STICKY
            }
            ACTION_PAUSE -> {
                commandSink?.invoke("pause")
                return START_NOT_STICKY
            }
            ACTION_PREV -> {
                commandSink?.invoke("previous")
                return START_NOT_STICKY
            }
            ACTION_NEXT -> {
                commandSink?.invoke("next")
                return START_NOT_STICKY
            }
            ACTION_STOP -> {
                // Do not stop a new owner that attached after this intent was queued.
                if (currentAssetId.isEmpty()) stopPlaybackService()
                return START_NOT_STICKY
            }
        }

        if (currentAssetId.isEmpty()) {
            stopPlaybackService()
        } else {
            syncSessionAndNotification()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopPlaybackService()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        unregisterReceiver(noisyReceiver)
        serviceActive = false
        inForeground = false
        mediaSession?.run {
            isActive = false
            release()
        }
        mediaSession = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun stopPlaybackService() {
        if (inForeground) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            inForeground = false
        }
        getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        serviceActive = false
        stopSelf()
    }

    private fun syncSessionAndNotification() {
        val session = mediaSession ?: return

        val metaBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_MEDIA_ID, currentAssetId)
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, currentAlbum)
        if (currentDurationMs > 0L) {
            metaBuilder.putLong(MediaMetadata.METADATA_KEY_DURATION, currentDurationMs)
        }
        currentArtwork?.let {
            metaBuilder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it)
        }
        session.setMetadata(metaBuilder.build())

        var actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_STOP
        if (canSkipPrev) actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
        if (canSkipNext) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT

        val stateCode = when {
            isPlaying -> PlaybackState.STATE_PLAYING
            isBuffering -> PlaybackState.STATE_BUFFERING
            else -> PlaybackState.STATE_PAUSED
        }
        val pbState = PlaybackState.Builder()
            .setActions(actions)
            .setState(
                stateCode,
                positionMs,
                if (isPlaying) 1.0f else 0.0f,
                SystemClock.elapsedRealtime()
            )
            .build()
        session.setPlaybackState(pbState)

        if (isPlaying) {
            val notification = buildNotification(session)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                    )
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                inForeground = true
            } catch (_: RuntimeException) {
                // A notification alone cannot satisfy the foreground-service deadline.
                stopPlaybackService()
            }
        } else {
            if (inForeground) {
                stopForeground(STOP_FOREGROUND_DETACH)
                inForeground = false
            }
            postPausedSession(session)
        }
    }

    // Android 13+ exempts media-session notifications. This helper only
    // accepts a MediaSession and builds MediaStyle with its session token.
    @SuppressLint("NotificationPermission")
    private fun postPausedSession(session: MediaSession) {
        try {
            getSystemService(NotificationManager::class.java)
                ?.notify(NOTIFICATION_ID, buildNotification(session))
        } catch (_: SecurityException) {
            stopPlaybackService()
        }
    }

    private fun buildNotification(session: MediaSession): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(currentTitle)
            .setContentText(currentArtist)
            .setSubText(currentAlbum.takeIf { it.isNotBlank() })
            .setContentIntent(contentPending)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(isPlaying)
            .setShowWhen(false)

        currentArtwork?.let { builder.setLargeIcon(it) }

        val compactIndices = mutableListOf<Int>()
        var actionIndex = 0
        if (canSkipPrev) {
            builder.addAction(
                serviceAction(
                    android.R.drawable.ic_media_previous,
                    "上一首",
                    ACTION_PREV,
                    1
                )
            )
            compactIndices.add(actionIndex++)
        }
        builder.addAction(
            if (isPlaying) {
                serviceAction(android.R.drawable.ic_media_pause, "暂停", ACTION_PAUSE, 2)
            } else {
                serviceAction(android.R.drawable.ic_media_play, "播放", ACTION_PLAY, 3)
            }
        )
        compactIndices.add(actionIndex++)

        if (canSkipNext) {
            builder.addAction(
                serviceAction(android.R.drawable.ic_media_next, "下一首", ACTION_NEXT, 4)
            )
            compactIndices.add(actionIndex)
        }

        val style = Notification.MediaStyle()
            .setMediaSession(session.sessionToken)
            .setShowActionsInCompactView(*compactIndices.take(3).toIntArray())
        builder.style = style
        return builder.build()
    }

    private fun serviceAction(
        iconRes: Int,
        title: String,
        action: String,
        reqCode: Int
    ): Notification.Action {
        val intent = Intent(this, MediaPlaybackService::class.java).apply {
            this.action = action
        }
        val pi = PendingIntent.getService(
            this,
            reqCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Action.Builder(
            Icon.createWithResource(this, iconRes),
            title,
            pi
        ).build()
    }

    private fun ensureNotificationChannel() {
        val mgr = getSystemService(NotificationManager::class.java) ?: return
        if (mgr.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "媒体播放控制",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "用于后台音频与视频播放状态展示及锁屏控制"
            setShowBadge(false)
        }
        mgr.createNotificationChannel(channel)
    }
}
