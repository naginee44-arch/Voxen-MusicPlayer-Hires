package com.sonicflow.sonic_flow_player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.view.KeyEvent
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.media.app.NotificationCompat.MediaStyle
import androidx.media.session.MediaButtonReceiver

/**
 * Dedicated Android Foreground MediaPlayback Service with MediaSessionCompat + MediaStyle.
 * Displays the native Android/HyperOS/OneUI Lock Screen & Status Bar Media Player card
 * complete with Album Art, Seekbar, Shuffle, Previous, Play/Pause, Next, and Close (X).
 */
class MusicPlaybackService : Service() {

    companion object {
        const val CHANNEL_ID = "com.sonicflow.musicplayer.media.control.v4"
        const val NOTIFICATION_ID = 2026
        const val ACTION_PLAY = "com.sonicflow.action.PLAY"
        const val ACTION_PAUSE = "com.sonicflow.action.PAUSE"
        const val ACTION_NEXT = "com.sonicflow.action.NEXT"
        const val ACTION_PREV = "com.sonicflow.action.PREV"
        const val ACTION_SHUFFLE = "com.sonicflow.action.SHUFFLE"
        const val ACTION_CLOSE = "com.sonicflow.action.CLOSE"
        const val CUSTOM_ACTION_SHUFFLE = "com.sonicflow.custom.SHUFFLE"
        const val CUSTOM_ACTION_CLOSE = "com.sonicflow.custom.CLOSE"

        var onMediaAction: ((action: String, seekMs: Long?) -> Unit)? = null
        var musicDndEnabled: Boolean = false
        private var instance: MusicPlaybackService? = null

        private var lastTitle: String = "Voxen MusicPlayer-Hires"
        private var lastArtist: String = ""
        private var lastAlbum: String = ""
        private var lastArtPath: String? = null
        private var lastDurationMs: Long = 0L
        private var lastPositionMs: Long = 0L
        private var lastIsPlaying: Boolean = false
        private var lastShuffle: Boolean = false
        private var lastSkinType: String = "dark"
        private var lastSkinPrimary: Int = 0xFF0C0D12.toInt()
        private var lastSkinSecondary: Int = 0xFF00E5FF.toInt()
        private var lastSkinBgPath: String? = null
        private var lastUseCustomNotiCard: Boolean = true

        fun updatePlayback(
            context: Context,
            title: String,
            artist: String,
            album: String,
            artPath: String?,
            durationMs: Long,
            positionMs: Long,
            isPlaying: Boolean,
            shuffle: Boolean,
            skinType: String = "dark",
            skinPrimaryColor: Int = 0xFF0C0D12.toInt(),
            skinSecondaryColor: Int = 0xFF00E5FF.toInt(),
            skinBgPath: String? = null,
            useCustomNotiCard: Boolean = true
        ) {
            lastTitle = title
            lastArtist = artist
            lastAlbum = album
            lastArtPath = artPath
            lastDurationMs = durationMs
            lastPositionMs = positionMs
            lastIsPlaying = isPlaying
            lastShuffle = shuffle
            lastSkinType = skinType
            lastSkinPrimary = skinPrimaryColor
            lastSkinSecondary = skinSecondaryColor
            lastSkinBgPath = skinBgPath
            lastUseCustomNotiCard = useCustomNotiCard

            val svc = instance
            if (svc != null) {
                svc.refreshSessionAndNotification()
            } else {
                val intent = Intent(context, MusicPlaybackService::class.java)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(intent)
                    } else {
                        context.startService(intent)
                    }
                } catch (_: Exception) {
                    try {
                        context.startService(intent)
                    } catch (_: Exception) {}
                }
            }
        }

        fun stopService(context: Context) {
            instance?.stopSelfSafely()
            try {
                context.stopService(Intent(context, MusicPlaybackService::class.java))
            } catch (_: Exception) {}
        }
    }

    private lateinit var mediaSession: MediaSessionCompat
    private var cachedArtPath: String? = null
    private var cachedArtBitmap: Bitmap? = null
    private var cachedSkinnedKey: String? = null
    private var cachedSkinnedBgBitmap: Bitmap? = null
    private var cachedRoundedCoverPath: String? = null
    private var cachedRoundedCoverBitmap: Bitmap? = null

    // Headset multi-click detector (1 click = Play/Pause, 2 clicks = Next, 3 clicks = Prev)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var headsetClickCount = 0
    private val headsetClickRunnable = Runnable {
        val clicks = headsetClickCount
        headsetClickCount = 0
        when {
            clicks == 1 -> onMediaAction?.invoke("toggle_play_pause", null)
            clicks == 2 -> onMediaAction?.invoke("next", null)
            clicks >= 3 -> onMediaAction?.invoke("previous", null)
        }
    }

    // Phone/VoIP call-only auto-pause watcher (games & YouTube stay MODE_NORMAL -> NEVER pause!)
    private var wasInCallMode = false
    private var audioModeListener: AudioManager.OnModeChangedListener? = null

    private fun registerCallModeWatcher() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val listener = AudioManager.OnModeChangedListener { mode ->
                    // In Music DND mode, ignore MODE_RINGTONE so incoming calls NEVER pause or duck music!
                    val inCall = if (musicDndEnabled) {
                        mode == AudioManager.MODE_IN_CALL ||
                            mode == AudioManager.MODE_IN_COMMUNICATION
                    } else {
                        mode == AudioManager.MODE_RINGTONE ||
                            mode == AudioManager.MODE_IN_CALL ||
                            mode == AudioManager.MODE_IN_COMMUNICATION
                    }
                    if (inCall && !wasInCallMode) {
                        wasInCallMode = true
                        onMediaAction?.invoke("call_pause", null)
                    } else if (!inCall && wasInCallMode) {
                        wasInCallMode = false
                        onMediaAction?.invoke("call_resume", null)
                    }
                }
                audioModeListener = listener
                am.addOnModeChangedListener(mainExecutor, listener)
            } catch (_: Exception) {}
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        createNotificationChannel()
        registerCallModeWatcher()

        val mediaButtonReceiver = ComponentName(this, MediaButtonReceiver::class.java)
        val mediaButtonIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            component = mediaButtonReceiver
        }
        val mediaButtonPendingIntent = PendingIntent.getBroadcast(
            this,
            0,
            mediaButtonIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        mediaSession = MediaSessionCompat(
            this,
            "VoxenMusicSession",
            mediaButtonReceiver,
            mediaButtonPendingIntent
        ).apply {
            setFlags(
                MediaSessionCompat.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSessionCompat.FLAG_HANDLES_TRANSPORT_CONTROLS
            )
            setMediaButtonReceiver(mediaButtonPendingIntent)
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onMediaButtonEvent(mediaButtonEvent: Intent?): Boolean {
                    val keyEvent: KeyEvent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        mediaButtonEvent?.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        mediaButtonEvent?.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                    }
                    if (keyEvent != null && keyEvent.action == KeyEvent.ACTION_DOWN) {
                        when (keyEvent.keyCode) {
                            KeyEvent.KEYCODE_HEADSETHOOK -> {
                                headsetClickCount++
                                mainHandler.removeCallbacks(headsetClickRunnable)
                                mainHandler.postDelayed(headsetClickRunnable, 340L)
                                return true
                            }
                            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                                onMediaAction?.invoke("toggle_play_pause", null)
                                return true
                            }
                            KeyEvent.KEYCODE_MEDIA_PLAY -> {
                                onMediaAction?.invoke("play", null)
                                return true
                            }
                            KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                                onMediaAction?.invoke("pause", null)
                                return true
                            }
                            KeyEvent.KEYCODE_MEDIA_NEXT -> {
                                onMediaAction?.invoke("next", null)
                                return true
                            }
                            KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                                onMediaAction?.invoke("previous", null)
                                return true
                            }
                            KeyEvent.KEYCODE_MEDIA_STOP -> {
                                onMediaAction?.invoke("pause", null)
                                return true
                            }
                        }
                    }
                    return super.onMediaButtonEvent(mediaButtonEvent)
                }

                override fun onPlay() {
                    onMediaAction?.invoke("play", null)
                }

                override fun onPause() {
                    onMediaAction?.invoke("pause", null)
                }

                override fun onSkipToNext() {
                    onMediaAction?.invoke("next", null)
                }

                override fun onSkipToPrevious() {
                    onMediaAction?.invoke("previous", null)
                }

                override fun onSeekTo(pos: Long) {
                    onMediaAction?.invoke("seek", pos)
                }

                override fun onStop() {
                    onMediaAction?.invoke("close", null)
                    stopSelfSafely()
                }

                override fun onCustomAction(action: String?, extras: Bundle?) {
                    when (action) {
                        CUSTOM_ACTION_SHUFFLE -> onMediaAction?.invoke("shuffle", null)
                        CUSTOM_ACTION_CLOSE -> {
                            onMediaAction?.invoke("close", null)
                            stopSelfSafely()
                        }
                    }
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent != null) {
            MediaButtonReceiver.handleIntent(mediaSession, intent)
            when (intent.action) {
                ACTION_PLAY -> onMediaAction?.invoke("play", null)
                ACTION_PAUSE -> onMediaAction?.invoke("pause", null)
                ACTION_NEXT -> onMediaAction?.invoke("next", null)
                ACTION_PREV -> onMediaAction?.invoke("previous", null)
                ACTION_SHUFFLE -> onMediaAction?.invoke("shuffle", null)
                ACTION_CLOSE -> {
                    onMediaAction?.invoke("close", null)
                    stopSelfSafely()
                    return START_NOT_STICKY
                }
            }
        }
        refreshSessionAndNotification()
        return START_STICKY
    }

    private fun loadArtBitmap(path: String?): Bitmap? {
        if (path.isNullOrEmpty()) return null
        if (path == cachedArtPath && cachedArtBitmap != null) return cachedArtBitmap
        return try {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, opts)
            var sampleSize = 1
            while (opts.outWidth / sampleSize > 512 || opts.outHeight / sampleSize > 512) {
                sampleSize *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            val bmp = BitmapFactory.decodeFile(path, decodeOpts)
            cachedArtPath = path
            cachedArtBitmap = bmp
            bmp
        } catch (_: Exception) {
            null
        }
    }

    private fun blendColor(base: Int, tint: Int, ratio: Float): Int {
        val inv = 1f - ratio
        val r = (Color.red(base) * inv + Color.red(tint) * ratio).toInt().coerceIn(0, 255)
        val g = (Color.green(base) * inv + Color.green(tint) * ratio).toInt().coerceIn(0, 255)
        val b = (Color.blue(base) * inv + Color.blue(tint) * ratio).toInt().coerceIn(0, 255)
        return Color.rgb(r, g, b)
    }

    private fun buildRoundedCoverBitmap(rawArt: Bitmap?): Bitmap? {
        if (rawArt == null) return null
        if (lastArtPath == cachedRoundedCoverPath && cachedRoundedCoverBitmap != null) {
            return cachedRoundedCoverBitmap
        }
        val size = 192
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val dst = RectF(0f, 0f, size.toFloat(), size.toFloat())
        val clipPath = Path().apply {
            addRoundRect(dst, 26f, 26f, Path.Direction.CW)
        }
        canvas.clipPath(clipPath)
        val scale = maxOf(size.toFloat() / rawArt.width, size.toFloat() / rawArt.height)
        val dw = rawArt.width * scale
        val dh = rawArt.height * scale
        canvas.drawBitmap(
            rawArt,
            null,
            RectF((size - dw) / 2f, (size - dh) / 2f, (size + dw) / 2f, (size + dh) / 2f),
            Paint(Paint.FILTER_BITMAP_FLAG)
        )
        cachedRoundedCoverPath = lastArtPath
        cachedRoundedCoverBitmap = out
        return out
    }

    /// Renders the FULL-CARD skin background for the custom Notification & Lock Screen player!
    /// Album cover remains 100% original & untouched on the left!
    private fun buildNotificationBgBitmap(): Bitmap {
        val key = "$lastSkinType|$lastSkinPrimary|$lastSkinSecondary|${lastSkinBgPath ?: ""}"
        if (key == cachedSkinnedKey && cachedSkinnedBgBitmap != null) {
            return cachedSkinnedBgBitmap!!
        }

        val wInt = 960
        val hInt = 360
        val out = Bitmap.createBitmap(wInt, hInt, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val w = wInt.toFloat()
        val h = hInt.toFloat()

        // Clip entire background to sleek rounded corners matching HyperOS card curvature!
        val roundedClip = Path().apply {
            addRoundRect(RectF(0f, 0f, w, h), 44f, 44f, Path.Direction.CW)
        }
        canvas.clipPath(roundedClip)

        when (lastSkinType) {
            "duoTone" -> {
                // Sharp EVA-01 / Dual-Tone diagonal split across the ENTIRE notification card!
                val pTone = blendColor(0xFF0E091A.toInt(), lastSkinPrimary, 0.72f)
                val sTone = blendColor(0xFF06160B.toInt(), lastSkinSecondary, 0.56f)

                val leftPlate = Path().apply {
                    moveTo(0f, 0f)
                    lineTo(w * 0.62f, 0f)
                    lineTo(w * 0.44f, h)
                    lineTo(0f, h)
                    close()
                }
                canvas.drawPath(leftPlate, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = pTone })

                val rightPlate = Path().apply {
                    moveTo(w * 0.62f, 0f)
                    lineTo(w, 0f)
                    lineTo(w, h)
                    lineTo(w * 0.44f, h)
                    close()
                }
                canvas.drawPath(rightPlate, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sTone })

                // Sharp neon diagonal divider slash
                canvas.drawLine(
                    w * 0.62f, -6f, w * 0.44f, h + 6f,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 9f
                        color = lastSkinSecondary
                    }
                )
                // Parallel mecha pinstripe
                canvas.drawLine(
                    w * 0.62f - 18f, -6f, w * 0.44f - 18f, h + 6f,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 4f
                        color = lastSkinPrimary
                    }
                )
                // Subtle top & bottom neon trim
                val trim = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = lastSkinSecondary }
                canvas.drawRect(0f, 0f, w, 4f, trim)
                canvas.drawRect(0f, h - 4f, w, h, trim)
            }
            "customPhoto" -> {
                val bgBmp = loadArtBitmap(lastSkinBgPath)
                if (bgBmp != null) {
                    val scale = maxOf(w / bgBmp.width, h / bgBmp.height)
                    val dw = bgBmp.width * scale
                    val dh = bgBmp.height * scale
                    canvas.drawBitmap(
                        bgBmp,
                        null,
                        RectF((w - dw) / 2f, (h - dh) / 2f, (w + dw) / 2f, (h + dh) / 2f),
                        Paint(Paint.FILTER_BITMAP_FLAG)
                    )
                    canvas.drawColor(Color.argb(135, 0, 0, 0))
                } else {
                    canvas.drawColor(0xFF121622.toInt())
                }
            }
            "dark" -> {
                canvas.drawColor(0xFF0E1017.toInt())
            }
            else -> {
                val gradPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f, 0f, w, h,
                        intArrayOf(
                            blendColor(0xFF0A0C16.toInt(), lastSkinPrimary, 0.85f),
                            blendColor(0xFF080A12.toInt(), lastSkinSecondary, 0.42f)
                        ),
                        null,
                        Shader.TileMode.CLAMP
                    )
                }
                canvas.drawRect(0f, 0f, w, h, gradPaint)
            }
        }

        cachedSkinnedKey = key
        cachedSkinnedBgBitmap = out
        return out
    }

    private fun fmtTime(ms: Long): String {
        val totalSec = (ms / 1000L).coerceAtLeast(0L)
        val m = totalSec / 60L
        val s = totalSec % 60L
        return String.format("%02d:%02d", m, s)
    }

    private fun refreshSessionAndNotification() {
        val rawArtBitmap = loadArtBitmap(lastArtPath)
        val roundedCover = buildRoundedCoverBitmap(rawArtBitmap)
        val bgBitmap = buildNotificationBgBitmap()

        // 1. Keep MediaMetadata updated with CLEAN original album art (for Bluetooth / Smartwatch / Car)
        val metadataBuilder = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, lastTitle)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, lastArtist)
            .putString(MediaMetadataCompat.METADATA_KEY_ALBUM, lastAlbum)
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, lastDurationMs)

        if (rawArtBitmap != null) {
            metadataBuilder.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, rawArtBitmap)
            metadataBuilder.putBitmap(MediaMetadataCompat.METADATA_KEY_ART, rawArtBitmap)
        }
        mediaSession.setMetadata(metadataBuilder.build())

        // 2. Update PlaybackState (for Bluetooth / headset media buttons)
        val actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_SEEK_TO or
            PlaybackStateCompat.ACTION_STOP

        val stateCode = if (lastIsPlaying) {
            PlaybackStateCompat.STATE_PLAYING
        } else {
            PlaybackStateCompat.STATE_PAUSED
        }

        val stateBuilder = PlaybackStateCompat.Builder()
            .setActions(actions)
            .setState(stateCode, lastPositionMs, if (lastIsPlaying) 1.0f else 0.0f)

        mediaSession.setPlaybackState(stateBuilder.build())
        if (!mediaSession.isActive) {
            mediaSession.isActive = true
        }

        // 3. Build Notification (Custom Skinned Card OR System MediaStyle with Seekbar)
        val notification = if (lastUseCustomNotiCard) {
            buildCustomSkinnedNotification(bgBitmap, roundedCover)
        } else {
            buildSystemMediaNotification(rawArtBitmap)
        }
        // Also update the Home Screen Widget live with the same skin & track!
        VoxenWidgetProvider.updateAllWidgets(
            context = applicationContext,
            title = lastTitle,
            artist = lastArtist,
            isPlaying = lastIsPlaying,
            bgBitmap = bgBitmap,
            coverBitmap = roundedCover
        )
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceCompat.startForeground(
                    this,
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, notification)
        }
    }

    private fun actionPendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MusicPlaybackService::class.java).apply {
            this.action = action
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getService(this, requestCode, intent, flags)
    }

    private fun buildSystemMediaNotification(artBitmap: Bitmap?): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val playPauseIcon = if (lastIsPlaying) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val playPauseAction = if (lastIsPlaying) ACTION_PAUSE else ACTION_PLAY
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_music)
            .setContentTitle(lastTitle)
            .setContentText(lastArtist)
            .setSubText(lastAlbum)
            .setContentIntent(contentIntent)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setOngoing(lastIsPlaying)
            .addAction(
                if (lastShuffle) R.drawable.ic_shuffle_on else R.drawable.ic_shuffle_off,
                if (lastShuffle) "Shuffle On" else "Shuffle Off",
                actionPendingIntent(ACTION_SHUFFLE, 1)
            )
            .addAction(
                android.R.drawable.ic_media_previous,
                "Previous",
                actionPendingIntent(ACTION_PREV, 2)
            )
            .addAction(
                playPauseIcon,
                if (lastIsPlaying) "Pause" else "Play",
                actionPendingIntent(playPauseAction, 3)
            )
            .addAction(
                android.R.drawable.ic_media_next,
                "Next",
                actionPendingIntent(ACTION_NEXT, 4)
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Close",
                actionPendingIntent(ACTION_CLOSE, 5)
            )
            .setStyle(
                MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(1, 2, 3)
            )
        if (artBitmap != null) {
            builder.setLargeIcon(artBitmap)
        }
        return builder.build()
    }

    private fun computeOuterNotificationColor(bgBitmap: Bitmap): Int {
        return when (lastSkinType) {
            "duoTone" -> blendColor(0xFF0E091A.toInt(), lastSkinPrimary, 0.72f)
            "dark" -> 0xFF0E1017.toInt()
            "customPhoto" -> {
                // Sample average color from the darkened custom photo so the outer container blends seamlessly!
                try {
                    val sample = Bitmap.createScaledBitmap(bgBitmap, 4, 4, true)
                    var r = 0; var g = 0; var b = 0
                    for (y in 0 until 4) {
                        for (x in 0 until 4) {
                            val px = sample.getPixel(x, y)
                            r += Color.red(px)
                            g += Color.green(px)
                            b += Color.blue(px)
                        }
                    }
                    sample.recycle()
                    Color.rgb(r / 16, g / 16, b / 16)
                } catch (_: Exception) {
                    0xFF14141A.toInt()
                }
            }
            else -> blendColor(0xFF0A0C16.toInt(), lastSkinPrimary, 0.85f)
        }
    }

    private fun buildCustomSkinnedNotification(bgBitmap: Bitmap, coverBitmap: Bitmap?): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val playPauseIcon = if (lastIsPlaying) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val playPauseAction = if (lastIsPlaying) ACTION_PAUSE else ACTION_PLAY
        val shuffleIcon = if (lastShuffle) R.drawable.ic_shuffle_on else R.drawable.ic_shuffle_off
        val progress = if (lastDurationMs > 0L) {
            ((lastPositionMs * 1000L) / lastDurationMs).toInt().coerceIn(0, 1000)
        } else {
            0
        }

        val largeViews = RemoteViews(packageName, R.layout.notification_player_expanded).apply {
            setImageViewBitmap(R.id.noti_bg, bgBitmap)
            if (coverBitmap != null) {
                setImageViewBitmap(R.id.noti_cover, coverBitmap)
            } else {
                setImageViewResource(R.id.noti_cover, R.mipmap.ic_launcher)
            }
            setTextViewText(R.id.noti_title, lastTitle)
            setTextViewText(R.id.noti_artist, lastArtist)
            setTextViewText(R.id.noti_time, "${fmtTime(lastPositionMs)} / ${fmtTime(lastDurationMs)}")
            setProgressBar(R.id.noti_progress, 1000, progress, false)
            setImageViewResource(R.id.btn_shuffle, shuffleIcon)
            setImageViewResource(R.id.btn_play_pause, playPauseIcon)
            setOnClickPendingIntent(R.id.btn_shuffle, actionPendingIntent(ACTION_SHUFFLE, 1))
            setOnClickPendingIntent(R.id.btn_prev, actionPendingIntent(ACTION_PREV, 2))
            setOnClickPendingIntent(R.id.btn_play_pause, actionPendingIntent(playPauseAction, 3))
            setOnClickPendingIntent(R.id.btn_next, actionPendingIntent(ACTION_NEXT, 4))
            setOnClickPendingIntent(R.id.btn_close, actionPendingIntent(ACTION_CLOSE, 5))
        }

        val outerCardColor = computeOuterNotificationColor(bgBitmap)

        // Use the LARGE full-size 164dp skinned card for BOTH compact & expanded views,
        // colorize the outer notification container so there is NO harsh white border,
        // pinned ABOVE all other notifications, and visible on Lock Screen!
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_music)
            .setContentTitle(lastTitle)
            .setContentText(lastArtist)
            .setContentIntent(contentIntent)
            .setCustomContentView(largeViews)
            .setCustomBigContentView(largeViews)
            .setColor(outerCardColor)
            .setColorized(true)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setSortKey("0000")
            .setWhen(System.currentTimeMillis() + 31_536_000_000L)
            .setShowWhen(false)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                "ตัวควบคุมเพลง Voxen (แถบสถานะ & หน้าจอล็อก)",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "แสดงตัวควบคุมการเล่นเพลงพร้อมสกินด้านบนสุดของแถบสถานะและหน้าจอล็อก"
                setSound(null, null)
                enableVibration(false)
                enableLights(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(channel)
        }
    }

    fun stopSelfSafely() {
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {}
        try {
            mediaSession.isActive = false
        } catch (_: Exception) {}
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        instance = null
        mainHandler.removeCallbacks(headsetClickRunnable)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                audioModeListener?.let { am.removeOnModeChangedListener(it) }
            } catch (_: Exception) {}
        }
        audioModeListener = null
        try {
            mediaSession.isActive = false
            mediaSession.release()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}

