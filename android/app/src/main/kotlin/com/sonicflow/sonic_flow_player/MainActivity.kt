package com.sonicflow.sonic_flow_player

import android.app.NotificationManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.RingtoneManager
import android.media.audiofx.BassBoost
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.PresetReverb
import android.media.audiofx.Virtualizer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.sonicflow.audio_fx"
    private var methodChannel: MethodChannel? = null
    private data class DeckEffects(
        var bassBoost: BassBoost? = null,
        var virtualizer: Virtualizer? = null,
        var presetReverb: PresetReverb? = null,
        var dynamicsProcessing: DynamicsProcessing? = null
    ) {
        fun release() {
            try { bassBoost?.release() } catch (_: Exception) {}
            try { virtualizer?.release() } catch (_: Exception) {}
            try { presetReverb?.release() } catch (_: Exception) {}
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                try { dynamicsProcessing?.release() } catch (_: Exception) {}
            }
            bassBoost = null
            virtualizer = null
            presetReverb = null
            dynamicsProcessing = null
        }
    }

    private val deckEffectsMap = LinkedHashMap<Int, DeckEffects>()
    private var lastBassStrength: Int = 0
    private var lastBassEnabled: Boolean = false
    private var lastVirtStrength: Int = 0
    private var lastVirtEnabled: Boolean = false
    private var lastReverbEnabled: Boolean = false
    private var lastReverbPreset: Int = 5
    private var lastCompressorEnabled: Boolean = false
    private var lastCompressorStrength: Float = 0.5f
    private var lastMuteMode: Int = 0
    private val mainHandler = Handler(Looper.getMainLooper())
    private var audioDeviceCallback: AudioDeviceCallback? = null
    private var savedInterruptionFilter: Int? = null
    private var savedRingerMode: Int? = null

    private fun detectActiveAudioDeviceName(): String {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                val bt = outputs.firstOrNull {
                    it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                        it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                        it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
                }
                if (bt != null) {
                    val name = bt.productName?.toString()?.trim()
                    return if (!name.isNullOrEmpty()) "Bluetooth: $name" else "Bluetooth Audio"
                }
                val usb = outputs.firstOrNull {
                    it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                        it.type == AudioDeviceInfo.TYPE_USB_DEVICE
                }
                if (usb != null) {
                    val name = usb.productName?.toString()?.trim()
                    return if (!name.isNullOrEmpty()) "USB DAC: $name" else "USB Audio / DAC"
                }
                val wired = outputs.firstOrNull {
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                        it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET
                }
                if (wired != null) return "หูฟังมีสาย (3.5mm)"
            }
            "ลำโพงเครื่อง"
        } catch (_: Exception) {
            "ลำโพงเครื่อง"
        }
    }

    private fun registerAudioDeviceWatcher() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val cb = object : AudioDeviceCallback() {
                override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                    notifyAudioDeviceChanged()
                }
                override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                    notifyAudioDeviceChanged()
                }
            }
            audioDeviceCallback = cb
            am.registerAudioDeviceCallback(cb, mainHandler)
        } catch (_: Exception) {}
    }

    private fun notifyAudioDeviceChanged() {
        val name = detectActiveAudioDeviceName()
        mainHandler.post {
            methodChannel?.invokeMethod("onAudioDeviceChanged", name)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighRefreshRate()
    }

    private fun enableHighRefreshRate() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val currentDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    display
                } else {
                    @Suppress("DEPRECATION")
                    windowManager.defaultDisplay
                }
                val supportedModes = currentDisplay?.supportedModes ?: return
                val currentMode = currentDisplay.mode
                val bestMode = supportedModes
                    .filter {
                        it.physicalWidth == currentMode.physicalWidth &&
                            it.physicalHeight == currentMode.physicalHeight
                    }
                    .maxByOrNull { it.refreshRate }
                if (bestMode != null && bestMode.modeId != currentMode.modeId) {
                    val params = window.attributes
                    params.preferredDisplayModeId = bestMode.modeId
                    window.attributes = params
                }
            }
        } catch (_: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        registerAudioDeviceWatcher()

        // Forward Lock Screen & Status Bar media button clicks straight to Flutter!
        MusicPlaybackService.onMediaAction = { action, seekMs ->
            mainHandler.post {
                val args = mutableMapOf<String, Any>("action" to action)
                if (seekMs != null) args["seekMs"] = seekMs
                methodChannel?.invokeMethod("onMediaAction", args)
            }
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "initEffects" -> {
                    val sessionId = call.argument<Int>("sessionId") ?: 0
                    initAudioEffects(sessionId)
                    result.success(true)
                }
                "setBassBoost" -> {
                    val strength = (call.argument<Int>("strength") ?: 0).coerceIn(0, 1000)
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    lastBassStrength = strength
                    lastBassEnabled = enabled && strength > 0
                    for (fx in deckEffectsMap.values) {
                        applyBassBoostTo(fx)
                    }
                    result.success(true)
                }
                "setVirtualizer" -> {
                    val strength = (call.argument<Int>("strength") ?: 0).coerceIn(0, 1000)
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    lastVirtStrength = strength
                    lastVirtEnabled = enabled && strength > 0
                    for (fx in deckEffectsMap.values) {
                        applyVirtualizerTo(fx)
                    }
                    result.success(true)
                }
                "setReverb" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val preset = (call.argument<Int>("preset") ?: 5).coerceIn(1, 6)
                    lastReverbEnabled = enabled
                    lastReverbPreset = preset
                    for (fx in deckEffectsMap.values) {
                        applyReverbTo(fx)
                    }
                    result.success(true)
                }
                "setCompressor" -> {
                    lastCompressorEnabled = call.argument<Boolean>("enabled") ?: false
                    lastCompressorStrength = ((call.argument<Number>("strength") ?: 0.5).toFloat()).coerceIn(0f, 1f)
                    for (fx in deckEffectsMap.values) {
                        applyDynamicsProcessingTo(fx)
                    }
                    result.success(true)
                }
                "setMuteMode" -> {
                    lastMuteMode = (call.argument<Int>("mode") ?: 0).coerceIn(0, 3)
                    for (fx in deckEffectsMap.values) {
                        applyDynamicsProcessingTo(fx)
                    }
                    result.success(true)
                }
                "setMusicDndMode" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val openSettings = call.argument<Boolean>("openSettings") ?: true
                    result.success(applyMusicDndMode(enabled, openSettings))
                }
                "processVocalRemoval" -> {
                    val filePath = call.argument<String>("filePath")
                    val mode = call.argument<String>("mode") ?: "fast_no_vocals"
                    if (filePath.isNullOrEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val outPath = VocalRemoverProcessor.processTrack(
                            context = applicationContext,
                            inputPath = filePath,
                            mode = mode,
                            onProgress = { pct ->
                                mainHandler.post {
                                    methodChannel?.invokeMethod("onStemProgress", pct)
                                }
                            }
                        )
                        mainHandler.post {
                            result.success(outPath)
                        }
                    }.start()
                }
                "processHqPitch" -> {
                    val filePath = call.argument<String>("filePath")
                    val semitones = (call.argument<Number>("semitones") ?: 0.0).toDouble()
                    if (filePath.isNullOrEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val outPath = StudioPitchProcessor.processToPitchShiftedWav(
                            context = applicationContext,
                            inputPath = filePath,
                            semitones = semitones,
                            onProgress = { pct ->
                                mainHandler.post {
                                    methodChannel?.invokeMethod("onPitchProgress", pct)
                                }
                            }
                        )
                        mainHandler.post {
                            result.success(outPath)
                        }
                    }.start()
                }
                "cancelHqPitch" -> {
                    StudioPitchProcessor.cancelActive()
                    result.success(true)
                }
                "resolvePlayableAudio" -> {
                    val filePath = call.argument<String>("filePath")
                    val force = call.argument<Boolean>("force") ?: false
                    if (filePath.isNullOrEmpty()) {
                        result.success(filePath)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val resolved = try {
                            M4aCompatDecoder.resolvePlayablePath(
                                context = applicationContext,
                                inputPath = filePath,
                                force = force
                            )
                        } catch (_: Throwable) {
                            filePath
                        }
                        mainHandler.post {
                            result.success(resolved)
                        }
                    }.start()
                }
                "prewarmPlayableAudio" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrEmpty()) {
                        result.success(filePath)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val resolved = try {
                            M4aCompatDecoder.prewarmIfNeeded(
                                context = applicationContext,
                                inputPath = filePath
                            )
                        } catch (_: Throwable) {
                            filePath
                        }
                        mainHandler.post {
                            result.success(resolved)
                        }
                    }.start()
                }
                "updateMediaNotification" -> {
                    val title = call.argument<String>("title") ?: "Voxen MusicPlayer-Hires"
                    val artist = call.argument<String>("artist") ?: ""
                    val album = call.argument<String>("album") ?: ""
                    val artPath = call.argument<String>("artPath")
                    val durationMs = (call.argument<Number>("durationMs") ?: 0).toLong()
                    val positionMs = (call.argument<Number>("positionMs") ?: 0).toLong()
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val shuffle = call.argument<Boolean>("shuffle") ?: false
                    val skinType = call.argument<String>("skinType") ?: "dark"
                    val skinPrimaryColor = (call.argument<Number>("skinPrimaryColor") ?: 0xFF0C0D12).toInt()
                    val skinSecondaryColor = (call.argument<Number>("skinSecondaryColor") ?: 0xFF00E5FF).toInt()
                    val skinBgPath = call.argument<String>("skinBgPath")
                    val useCustomNotiCard = call.argument<Boolean>("useCustomNotiCard") ?: true
                    MusicPlaybackService.updatePlayback(
                        context = applicationContext,
                        title = title,
                        artist = artist,
                        album = album,
                        artPath = artPath,
                        durationMs = durationMs,
                        positionMs = positionMs,
                        isPlaying = isPlaying,
                        shuffle = shuffle,
                        skinType = skinType,
                        skinPrimaryColor = skinPrimaryColor,
                        skinSecondaryColor = skinSecondaryColor,
                        skinBgPath = skinBgPath,
                        useCustomNotiCard = useCustomNotiCard
                    )
                    result.success(true)
                }
                "getActiveAudioDeviceName" -> {
                    result.success(detectActiveAudioDeviceName())
                }
                "shareAudioFile" -> {
                    val filePath = call.argument<String>("filePath")
                    val title = call.argument<String>("title") ?: "แชร์ไฟล์เพลง"
                    if (filePath.isNullOrEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(filePath)
                        if (!file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "audio/*"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            putExtra(Intent.EXTRA_SUBJECT, title)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(shareIntent, "แชร์เพลง: $title"))
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "setAsRingtone" -> {
                    val filePath = call.argument<String>("filePath")
                    val title = call.argument<String>("title") ?: "Voxen Ringtone"
                    if (filePath.isNullOrEmpty()) {
                        result.success("INVALID_PATH")
                        return@setMethodCallHandler
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                            !Settings.System.canWrite(this)
                        ) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_WRITE_SETTINGS,
                                Uri.parse("package:$packageName")
                            ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                            startActivity(intent)
                            result.success("NEED_PERMISSION")
                            return@setMethodCallHandler
                        }
                        val file = File(filePath)
                        if (!file.exists()) {
                            result.success("FILE_NOT_FOUND")
                            return@setMethodCallHandler
                        }
                        val values = ContentValues().apply {
                            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                            put(MediaStore.MediaColumns.TITLE, title)
                            put(MediaStore.MediaColumns.MIME_TYPE, "audio/*")
                            put(MediaStore.Audio.Media.IS_RINGTONE, true)
                            put(MediaStore.Audio.Media.IS_MUSIC, true)
                        }
                        val resolver = contentResolver
                        val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                        if (uri != null) {
                            resolver.openOutputStream(uri)?.use { out ->
                                file.inputStream().use { input -> input.copyTo(out) }
                            }
                            RingtoneManager.setActualDefaultRingtoneUri(
                                this,
                                RingtoneManager.TYPE_RINGTONE,
                                uri
                            )
                            result.success("OK")
                        } else {
                            result.success("INSERT_FAILED")
                        }
                    } catch (e: Exception) {
                        result.success("ERROR:${e.message}")
                    }
                }
                "stopMediaNotification" -> {
                    MusicPlaybackService.stopService(applicationContext)
                    result.success(true)
                }
                "releaseEffects" -> {
                    releaseAudioEffects()
                    result.success(true)
                }
                "moveToBackground" -> {
                    moveTaskToBack(true)
                    result.success(true)
                }
                "getInstalledApkInfo" -> {
                    try {
                        val pkgInfo = packageManager.getPackageInfo(packageName, 0)
                        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pkgInfo.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pkgInfo.versionCode.toLong()
                        }
                        val apkFile = File(applicationInfo.sourceDir)
                        val apkSize = if (apkFile.exists()) apkFile.length() else 0L
                        result.success(
                            mapOf(
                                "versionName" to (pkgInfo.versionName ?: "1.0.0"),
                                "versionCode" to versionCode,
                                "lastUpdateTimeMs" to pkgInfo.lastUpdateTime,
                                "apkSizeBytes" to apkSize
                            )
                        )
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrEmpty()) {
                        result.success("INVALID_PATH")
                        return@setMethodCallHandler
                    }
                    try {
                        val apkFile = File(filePath)
                        if (!apkFile.exists()) {
                            result.success("FILE_NOT_FOUND")
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success("NEED_PERMISSION")
                            return@setMethodCallHandler
                        }
                        val apkUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            apkFile
                        )
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(installIntent)
                        result.success("INSTALLING")
                    } catch (e: Exception) {
                        result.success("ERROR:${e.message}")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun applyBassBoostTo(fx: DeckEffects) {
        try {
            fx.bassBoost?.enabled = lastBassEnabled
            if (fx.bassBoost?.strengthSupported == true) {
                fx.bassBoost?.setStrength(lastBassStrength.coerceIn(0, 1000).toShort())
            }
        } catch (_: Exception) {}
    }

    private fun applyVirtualizerTo(fx: DeckEffects) {
        try {
            fx.virtualizer?.enabled = lastVirtEnabled
            if (fx.virtualizer?.strengthSupported == true) {
                fx.virtualizer?.setStrength(lastVirtStrength.coerceIn(0, 1000).toShort())
            }
        } catch (_: Exception) {}
    }

    private fun applyReverbTo(fx: DeckEffects) {
        try {
            fx.presetReverb?.preset = lastReverbPreset.coerceIn(1, 6).toShort()
            fx.presetReverb?.enabled = lastReverbEnabled
        } catch (_: Exception) {}
    }

    private fun applyMusicDndMode(enabled: Boolean, openSettings: Boolean): String {
        MusicPlaybackService.musicDndEnabled = enabled
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return "OK"
        return try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (!nm.isNotificationPolicyAccessGranted) {
                if (enabled && openSettings) {
                    val intent = Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                }
                return if (enabled) "NEED_PERMISSION" else "OK"
            }

            if (enabled) {
                if (savedInterruptionFilter == null) {
                    savedInterruptionFilter = nm.currentInterruptionFilter
                }
                if (savedRingerMode == null) {
                    savedRingerMode = am.ringerMode
                }
                // Silence all notification chimes & call ringtone audio while keeping
                // STREAM_MUSIC 100% uninterrupted with ZERO ducking!
                // If user's phone was on Normal/Vibrate, switch ringer to Vibrate so calls can still vibrate silently.
                if (am.ringerMode == AudioManager.RINGER_MODE_NORMAL) {
                    try {
                        am.ringerMode = AudioManager.RINGER_MODE_VIBRATE
                    } catch (_: Exception) {}
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        val policy = NotificationManager.Policy(
                            NotificationManager.Policy.PRIORITY_CATEGORY_MEDIA or
                                NotificationManager.Policy.PRIORITY_CATEGORY_ALARMS,
                            0,
                            0,
                            NotificationManager.Policy.SUPPRESSED_EFFECT_AMBIENT
                        )
                        nm.notificationPolicy = policy
                        nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
                    } else {
                        nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALARMS)
                    }
                } catch (_: Exception) {
                    nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALARMS)
                }
            } else {
                val restoreFilter = savedInterruptionFilter ?: NotificationManager.INTERRUPTION_FILTER_ALL
                savedInterruptionFilter = null
                try {
                    nm.setInterruptionFilter(restoreFilter)
                } catch (_: Exception) {}
                val restoreRinger = savedRingerMode
                savedRingerMode = null
                if (restoreRinger != null) {
                    try {
                        am.ringerMode = restoreRinger
                    } catch (_: Exception) {}
                }
            }
            "OK"
        } catch (e: Exception) {
            "ERROR:${e.message}"
        }
    }

    private fun initAudioEffects(sessionId: Int) {
        if (sessionId <= 0 || deckEffectsMap.containsKey(sessionId)) return

        // Keep up to 2 active deck sessions (Deck A & Deck B) simultaneously so
        // crossfade NEVER tears down the outgoing deck's DSP while it is playing!
        while (deckEffectsMap.size >= 2) {
            val oldestKey = deckEffectsMap.keys.firstOrNull() ?: break
            deckEffectsMap.remove(oldestKey)?.release()
        }

        val fx = DeckEffects()
        try {
            fx.bassBoost = BassBoost(0, sessionId).apply { enabled = false }
        } catch (_: Exception) {
            fx.bassBoost = null
        }
        try {
            fx.virtualizer = Virtualizer(0, sessionId).apply { enabled = false }
        } catch (_: Exception) {
            fx.virtualizer = null
        }
        try {
            fx.presetReverb = PresetReverb(0, sessionId).apply { enabled = false }
        } catch (_: Exception) {
            fx.presetReverb = null
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val cfg = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                    2,
                    true, 6, // 6-band PreEQ for Mute Bass / Reduce Vocals / Vocal Focus
                    true, 3, // 3-band MBC Compressor
                    false, 0,
                    true     // Output Limiter
                ).build()
                fx.dynamicsProcessing = DynamicsProcessing(0, sessionId, cfg).apply {
                    enabled = false
                }
            } catch (_: Exception) {
                fx.dynamicsProcessing = null
            }
        }

        deckEffectsMap[sessionId] = fx
        applyBassBoostTo(fx)
        applyVirtualizerTo(fx)
        applyReverbTo(fx)
        applyDynamicsProcessingTo(fx)
    }

    private fun applyDynamicsProcessingTo(fx: DeckEffects) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        val dp = fx.dynamicsProcessing ?: return
        try {
            val needActive = lastCompressorEnabled || lastMuteMode != 0
            if (!needActive) {
                dp.enabled = false
                return
            }

            // 1. Pre-EQ 6 bands: [80Hz, 220Hz, 600Hz, 1600Hz, 4000Hz, 12000Hz]
            val cutoffs = floatArrayOf(120f, 300f, 900f, 2400f, 5500f, 16000f)
            val gains = when (lastMuteMode) {
                1 -> floatArrayOf(-24f, -18f, -2f, 0f, 0f, 0f)     // Mute Bass
                2 -> floatArrayOf(1f, 0f, -14f, -18f, -12f, 1.5f)  // Reduce Vocals (Center/Mid Cut)
                3 -> floatArrayOf(-16f, -10f, 3f, 4.5f, 2.5f, -8f) // Vocal Focus (Mute Bass/Sides)
                else -> floatArrayOf(0f, 0f, 0f, 0f, 0f, 0f)
            }
            val eq = DynamicsProcessing.Eq(true, lastMuteMode != 0, 6)
            for (i in 0 until 6) {
                eq.setBand(i, DynamicsProcessing.EqBand(true, cutoffs[i], gains[i]))
            }
            dp.setPreEqAllChannelsTo(eq)

            // 2. Multi-Band Compressor (3 bands) + Limiter
            val mbc = DynamicsProcessing.Mbc(true, lastCompressorEnabled, 3)
            if (lastCompressorEnabled) {
                val s = lastCompressorStrength
                val ratio = 1.8f + s * 4.2f
                val threshold = -12f - s * 16f
                val postGain = 1.5f + s * 4.5f
                val mbcCutoffs = floatArrayOf(250f, 2500f, 16000f)
                for (i in 0 until 3) {
                    mbc.setBand(
                        i,
                        DynamicsProcessing.MbcBand(
                            true,
                            mbcCutoffs[i],
                            8f,    // attackTime ms
                            80f,   // releaseTime ms
                            ratio,
                            threshold,
                            6f,    // kneeWidth dB
                            -90f,  // noiseGateThreshold
                            1f,    // expanderRatio
                            0f,    // preGain
                            postGain
                        )
                    )
                }
            }
            dp.setMbcAllChannelsTo(mbc)

            val limiter = DynamicsProcessing.Limiter(
                true,
                lastCompressorEnabled,
                0,
                5f,
                50f,
                10f,
                -1.0f,
                0f
            )
            dp.setLimiterAllChannelsTo(limiter)
            dp.enabled = true
        } catch (_: Exception) {}
    }

    private fun releaseAudioEffects() {
        for (fx in deckEffectsMap.values) {
            fx.release()
        }
        deckEffectsMap.clear()
    }

    override fun onDestroy() {
        if (isFinishing) {
            releaseAudioEffects()
        }
        super.onDestroy()
    }
}
