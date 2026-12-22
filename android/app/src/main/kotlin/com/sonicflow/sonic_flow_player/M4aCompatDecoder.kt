package com.sonicflow.sonic_flow_player

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.util.Log
import com.beatofthedrum.alacdecoder.AlacContext
import com.beatofthedrum.alacdecoder.AlacPacketBridge
import com.beatofthedrum.alacdecoder.AlacUtils
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Universal M4A / ALAC / Non-Standard AAC Compatibility Decoder for Android:
 * 1) Detects ALAC (Apple Lossless in .m4a) or codecs lacking a working ExoPlayer decoder.
 * 2) Decodes ALAC (16-bit & 24-bit lossless) via pure-Java AlacUtils into a cached WAV file.
 * 3) Decodes quirky/silent AAC/HE-AAC/xHE-AAC .m4a files via Android's software MediaCodec
 *    (c2.android.* / OMX.google.*) bypassing buggy vendor hardware DSP decoders.
 */
object M4aCompatDecoder {

    private const val TAG = "M4aCompatDecoder"

    /**
     * Fast check (< 3ms): returns true if this file is ALAC or uses a codec
     * that standard ExoPlayer cannot play cleanly on this device.
     */
    fun needsCompatDecode(inputPath: String): Boolean {
        val lower = inputPath.lowercase()
        if (!lower.endsWith(".m4a") && !lower.endsWith(".mp4") && !lower.endsWith(".aac")) {
            return false
        }
        val file = File(inputPath)
        if (!file.exists()) return false

        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(inputPath)
            var audioMime: String? = null
            var channels = 2
            var sampleRate = 44100
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioMime = mime
                    if (f.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                    if (f.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        sampleRate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    break
                }
            }
            if (audioMime == null) return true
            val mimeLower = audioMime.lowercase()
            // ALAC in .m4a almost always fails or plays silently on Android ExoPlayer!
            if (mimeLower.contains("alac")) return true
            // Multi-channel (>2ch) or unusual sample rate M4A often outputs silence on AudioTrack
            if (channels > 2 || sampleRate <= 0) return true
            // Check if device even has a decoder for this MIME
            val hasDecoder = findDecoderName(audioMime, preferSoftware = false) != null
            !hasDecoder
        } catch (_: Exception) {
            // MediaExtractor failed to parse container -> needs compat fallback (e.g. AlacUtils)
            true
        } finally {
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    /**
     * If [force] is false, returns [inputPath] immediately when native ExoPlayer can play it.
     * Otherwise decodes to a cached lossless WAV file in cacheDir/voxen_compat/ and returns its path.
     */
    fun resolvePlayablePath(
        context: Context,
        inputPath: String,
        force: Boolean = false
    ): String {
        val srcFile = File(inputPath)
        if (!srcFile.exists()) return inputPath
        if (!force && !needsCompatDecode(inputPath)) return inputPath

        val cacheDir = File(context.cacheDir, "voxen_compat").apply { mkdirs() }
        val key = "${inputPath}_${srcFile.lastModified()}_${srcFile.length()}_v2".hashCode().toUInt().toString(16)
        val outFile = File(cacheDir, "compat_$key.wav")
        if (outFile.exists() && outFile.length() > 44) {
            return outFile.absolutePath
        }

        // Keep at most 12 cached compat WAV files
        cacheDir.listFiles()
            ?.sortedByDescending { it.lastModified() }
            ?.drop(11)
            ?.forEach { it.delete() }

        val tmpFile = File(cacheDir, "compat_$key.tmp")
        if (tmpFile.exists()) tmpFile.delete()

        // 1) Try pure-Java ALAC lossless decoder first (handles all 16-bit & 24-bit Apple Lossless .m4a!)
        if (decodeAlacToWav(srcFile, tmpFile)) {
            if (outFile.exists()) outFile.delete()
            if (!tmpFile.renameTo(outFile)) {
                tmpFile.copyTo(outFile, overwrite = true)
                tmpFile.delete()
            }
            return outFile.absolutePath
        }

        // 2) Try Android software MediaCodec decoder (fixes silent/broken AAC, HE-AAC, xHE-AAC, multi-ch .m4a!)
        if (tmpFile.exists()) tmpFile.delete()
        if (decodeWithSoftwareMediaCodec(inputPath, tmpFile)) {
            if (outFile.exists()) outFile.delete()
            if (!tmpFile.renameTo(outFile)) {
                tmpFile.copyTo(outFile, overwrite = true)
                tmpFile.delete()
            }
            return outFile.absolutePath
        }

        try { tmpFile.delete() } catch (_: Exception) {}
        return inputPath
    }

    private fun decodeAlacToWav(srcFile: File, dstFile: File): Boolean {
        // Primary path: Android MediaExtractor demuxer + pure-Java AlacPacketBridge
        // Handles modern Apple Music / iTunes / 1.5MB-cover-art / iso5 / hlsf / cmfc .m4a ALAC files!
        if (decodeAlacViaMediaExtractor(srcFile.absolutePath, dstFile)) {
            return true
        }
        // Fallback path: jald's built-in QuickTime demuxer (in case MediaExtractor fails on legacy .m4a)
        var ac: AlacContext? = null
        var fos: BufferedOutputStream? = null
        return try {
            ac = AlacUtils.AlacOpenFileInput(AlacContext(), srcFile)
            if (ac == null || ac.error) return false

            val sampleRate = AlacUtils.AlacGetSampleRate(ac)
            val channels = AlacUtils.AlacGetNumChannels(ac).coerceIn(1, 2)
            val bitsPerSample = AlacUtils.AlacGetBitsPerSample(ac)
            val bytesPerSample = AlacUtils.AlacGetBytesPerSample(ac)
            if (sampleRate <= 0 || bytesPerSample !in 1..3) return false

            // Output 16-bit WAV (if 24-bit ALAC, downshift cleanly to 16-bit or keep 24-bit PCM WAV)
            val outBits = if (bitsPerSample == 24 || bytesPerSample == 3) 24 else 16
            val outBytesPerSample = outBits / 8

            fos = BufferedOutputStream(FileOutputStream(dstFile), 65536)
            fos.write(ByteArray(44))

            val dstSamples = IntArray(73728)
            var outBuf = ByteArray(73728 * 3)
            var totalPcmBytes = 0L

            while (true) {
                val bytesUnpacked = AlacUtils.AlacUnpackSamples(ac, dstSamples)
                if (ac.error) return false
                if (bytesUnpacked <= 0) break

                val sampleCount = bytesUnpacked / bytesPerSample
                val neededBytes = sampleCount * outBytesPerSample
                if (outBuf.size < neededBytes) outBuf = ByteArray(neededBytes)

                var w = 0
                if (outBytesPerSample == 3) {
                    for (i in 0 until sampleCount) {
                        val s = dstSamples[i]
                        outBuf[w++] = (s and 0xFF).toByte()
                        outBuf[w++] = ((s ushr 8) and 0xFF).toByte()
                        outBuf[w++] = ((s ushr 16) and 0xFF).toByte()
                    }
                } else if (bytesPerSample == 1) {
                    for (i in 0 until sampleCount) {
                        val s = dstSamples[i] shl 8
                        outBuf[w++] = (s and 0xFF).toByte()
                        outBuf[w++] = ((s ushr 8) and 0xFF).toByte()
                    }
                } else {
                    for (i in 0 until sampleCount) {
                        val s = dstSamples[i]
                        outBuf[w++] = (s and 0xFF).toByte()
                        outBuf[w++] = ((s ushr 8) and 0xFF).toByte()
                    }
                }

                fos.write(outBuf, 0, neededBytes)
                totalPcmBytes += neededBytes
            }

            fos.flush()
            fos.close()
            fos = null

            if (totalPcmBytes <= 0L) return false
            writeWavHeader(dstFile, sampleRate, channels, outBits, totalPcmBytes)
            true
        } catch (e: Exception) {
            Log.d(TAG, "Not ALAC or ALAC decode skipped: ${e.message}")
            false
        } finally {
            try { fos?.close() } catch (_: Exception) {}
            try { if (ac != null) AlacUtils.AlacCloseFile(ac) } catch (_: Exception) {}
        }
    }

    /**
     * Demuxes ALAC packets with Android's native [MediaExtractor] (which parses all modern
     * Apple Music / iTunes MP4 boxes cleanly) and decodes each frame with [AlacPacketBridge].
     */
    private fun decodeAlacViaMediaExtractor(inputPath: String, dstFile: File): Boolean {
        val extractor = MediaExtractor()
        var fos: BufferedOutputStream? = null
        return try {
            extractor.setDataSource(inputPath)
            var audioTrackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = (f.getString(MediaFormat.KEY_MIME) ?: "").lowercase()
                if (mime.contains("alac")) {
                    audioTrackIndex = i
                    format = f
                    break
                }
            }
            if (audioTrackIndex < 0 || format == null) return false

            val csd = format.getByteBuffer("csd-0") ?: return false
            val cookie = ByteArray(csd.remaining())
            csd.duplicate().get(cookie)

            val bridge = AlacPacketBridge.fromMagicCookie(cookie) ?: return false
            extractor.selectTrack(audioTrackIndex)

            val outBits = if (bridge.bitsPerSample == 24 || bridge.bytesPerSample == 3) 24 else 16
            val outBytesPerSample = outBits / 8

            fos = BufferedOutputStream(FileOutputStream(dstFile), 65536)
            fos.write(ByteArray(44))

            val readBuf = ByteBuffer.allocate(262144)
            var packetArr = ByteArray(262144)
            val dstSamples = IntArray((bridge.maxSamplesPerFrame * bridge.channels * 4).coerceAtLeast(73728))
            var outBuf = ByteArray(dstSamples.size * 3)
            var totalPcmBytes = 0L

            while (true) {
                readBuf.clear()
                var sampleSize = extractor.readSampleData(readBuf, 0)
                if (sampleSize < 0) break
                if (sampleSize == 0) {
                    if (!extractor.advance()) break
                    continue
                }
                if (packetArr.size < sampleSize) {
                    packetArr = ByteArray(sampleSize)
                }
                readBuf.position(0)
                readBuf.get(packetArr, 0, sampleSize)

                val bytesUnpacked = bridge.decodeFrame(packetArr, dstSamples)
                if (bytesUnpacked > 0) {
                    val sampleCount = bytesUnpacked / bridge.bytesPerSample
                    val neededBytes = sampleCount * outBytesPerSample
                    if (outBuf.size < neededBytes) outBuf = ByteArray(neededBytes)

                    var w = 0
                    if (outBytesPerSample == 3) {
                        for (i in 0 until sampleCount) {
                            val s = dstSamples[i]
                            outBuf[w++] = (s and 0xFF).toByte()
                            outBuf[w++] = ((s ushr 8) and 0xFF).toByte()
                            outBuf[w++] = ((s ushr 16) and 0xFF).toByte()
                        }
                    } else if (bridge.bytesPerSample == 1) {
                        for (i in 0 until sampleCount) {
                            val s = dstSamples[i] shl 8
                            outBuf[w++] = (s and 0xFF).toByte()
                            outBuf[w++] = ((s ushr 8) and 0xFF).toByte()
                        }
                    } else {
                        for (i in 0 until sampleCount) {
                            val s = dstSamples[i]
                            outBuf[w++] = (s and 0xFF).toByte()
                            outBuf[w++] = ((s ushr 8) and 0xFF).toByte()
                        }
                    }
                    fos.write(outBuf, 0, neededBytes)
                    totalPcmBytes += neededBytes
                }

                if (!extractor.advance()) break
            }

            fos.flush()
            fos.close()
            fos = null

            if (totalPcmBytes <= 0L) return false
            writeWavHeader(dstFile, bridge.sampleRate, bridge.channels, outBits, totalPcmBytes)
            true
        } catch (e: Exception) {
            Log.e(TAG, "MediaExtractor ALAC decode failed: ${e.message}")
            try { dstFile.delete() } catch (_: Exception) {}
            false
        } finally {
            try { fos?.close() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun decodeWithSoftwareMediaCodec(inputPath: String, dstFile: File): Boolean {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        var fos: BufferedOutputStream? = null
        return try {
            extractor.setDataSource(inputPath)
            var audioTrackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    format = f
                    break
                }
            }
            if (audioTrackIndex < 0 || format == null) return false

            extractor.selectTrack(audioTrackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: return false
            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channelCount = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                format.containsKey(MediaFormat.KEY_PCM_ENCODING)
            ) {
                pcmEncoding = format.getInteger(MediaFormat.KEY_PCM_ENCODING)
            }

            // Explicitly prefer software decoder (c2.android.* / OMX.google.*) to avoid buggy vendor DSPs!
            val swName = findDecoderName(mime, preferSoftware = true)
            codec = if (swName != null) {
                MediaCodec.createByCodecName(swName)
            } else {
                MediaCodec.createDecoderByType(mime)
            }
            codec.configure(format, null, null, 0)
            codec.start()

            fos = BufferedOutputStream(FileOutputStream(dstFile), 65536)
            fos.write(ByteArray(44))

            var totalPcmBytes = 0L
            var outByteBuf = ByteArray(16384)
            val bufferInfo = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false

            while (!outputDone) {
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val sampleSize = extractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(
                                    inIdx, 0, 0, 0L,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(
                                    inIdx, 0, sampleSize, extractor.sampleTime, 0
                                )
                                extractor.advance()
                            }
                        }
                    }
                }

                val outIdx = codec.dequeueOutputBuffer(bufferInfo, 10_000)
                if (outIdx >= 0) {
                    val outBuf = codec.getOutputBuffer(outIdx)
                    if (outBuf != null && bufferInfo.size > 0) {
                        outBuf.position(bufferInfo.offset)
                        outBuf.limit(bufferInfo.offset + bufferInfo.size)
                        outBuf.order(ByteOrder.LITTLE_ENDIAN)

                        val ch = channelCount.coerceAtLeast(1)
                        val written = writeNormalizedStereo16(
                            outBuf = outBuf,
                            byteCount = bufferInfo.size,
                            channelCount = ch,
                            pcmEncoding = pcmEncoding,
                            ensureBuf = { n ->
                                if (outByteBuf.size < n) outByteBuf = ByteArray(n)
                                outByteBuf
                            },
                            fos = fos
                        )
                        totalPcmBytes += written
                    }
                    codec.releaseOutputBuffer(outIdx, false)
                    if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        outputDone = true
                    }
                } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val newFmt = codec.outputFormat
                    if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        sampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        channelCount = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                        newFmt.containsKey(MediaFormat.KEY_PCM_ENCODING)
                    ) {
                        pcmEncoding = newFmt.getInteger(MediaFormat.KEY_PCM_ENCODING)
                    }
                }
            }

            fos.flush()
            fos.close()
            fos = null

            if (totalPcmBytes <= 0L) return false
            writeWavHeader(dstFile, sampleRate, 2, 16, totalPcmBytes)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Software MediaCodec decode failed: ${e.message}")
            false
        } finally {
            try { fos?.close() } catch (_: Exception) {}
            try { codec?.stop(); codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun writeNormalizedStereo16(
        outBuf: ByteBuffer,
        byteCount: Int,
        channelCount: Int,
        pcmEncoding: Int,
        ensureBuf: (Int) -> ByteArray,
        fos: BufferedOutputStream
    ): Int {
        return when (pcmEncoding) {
            AudioFormat.ENCODING_PCM_FLOAT -> {
                val fb = outBuf.asFloatBuffer()
                val frames = fb.remaining() / channelCount
                if (frames <= 0) return 0
                val needed = frames * 4
                val dst = ensureBuf(needed)
                var w = 0
                for (i in 0 until frames) {
                    val l = (fb.get(i * channelCount).coerceIn(-1f, 1f) * 32767f).toInt()
                    val r = if (channelCount >= 2) {
                        (fb.get(i * channelCount + 1).coerceIn(-1f, 1f) * 32767f).toInt()
                    } else l
                    dst[w++] = (l and 0xFF).toByte()
                    dst[w++] = ((l ushr 8) and 0xFF).toByte()
                    dst[w++] = (r and 0xFF).toByte()
                    dst[w++] = ((r ushr 8) and 0xFF).toByte()
                }
                fos.write(dst, 0, needed)
                needed
            }
            21 -> { // ENCODING_PCM_24BIT_PACKED
                val bpf = channelCount * 3
                val frames = byteCount / bpf
                if (frames <= 0) return 0
                val needed = frames * 4
                val dst = ensureBuf(needed)
                val base = outBuf.position()
                var w = 0
                for (i in 0 until frames) {
                    val off = base + i * bpf
                    // Top 16 bits of 24-bit sample (bytes 1 and 2)
                    val lLo = outBuf.get(off + 1)
                    val lHi = outBuf.get(off + 2)
                    val rLo = if (channelCount >= 2) outBuf.get(off + 4) else lLo
                    val rHi = if (channelCount >= 2) outBuf.get(off + 5) else lHi
                    dst[w++] = lLo; dst[w++] = lHi
                    dst[w++] = rLo; dst[w++] = rHi
                }
                fos.write(dst, 0, needed)
                needed
            }
            22 -> { // ENCODING_PCM_32BIT
                val ib = outBuf.asIntBuffer()
                val frames = ib.remaining() / channelCount
                if (frames <= 0) return 0
                val needed = frames * 4
                val dst = ensureBuf(needed)
                var w = 0
                for (i in 0 until frames) {
                    val l = ib.get(i * channelCount) shr 16
                    val r = if (channelCount >= 2) ib.get(i * channelCount + 1) shr 16 else l
                    dst[w++] = (l and 0xFF).toByte()
                    dst[w++] = ((l ushr 8) and 0xFF).toByte()
                    dst[w++] = (r and 0xFF).toByte()
                    dst[w++] = ((r ushr 8) and 0xFF).toByte()
                }
                fos.write(dst, 0, needed)
                needed
            }
            else -> { // ENCODING_PCM_16BIT
                val sb = outBuf.asShortBuffer()
                val frames = sb.remaining() / channelCount
                if (frames <= 0) return 0
                val needed = frames * 4
                val dst = ensureBuf(needed)
                var w = 0
                for (i in 0 until frames) {
                    val l = sb.get(i * channelCount).toInt()
                    val r = if (channelCount >= 2) sb.get(i * channelCount + 1).toInt() else l
                    dst[w++] = (l and 0xFF).toByte()
                    dst[w++] = ((l ushr 8) and 0xFF).toByte()
                    dst[w++] = (r and 0xFF).toByte()
                    dst[w++] = ((r ushr 8) and 0xFF).toByte()
                }
                fos.write(dst, 0, needed)
                needed
            }
        }
    }

    private fun findDecoderName(mime: String, preferSoftware: Boolean): String? {
        return try {
            val list = MediaCodecList(MediaCodecList.ALL_CODECS)
            var fallback: String? = null
            for (info in list.codecInfos) {
                if (info.isEncoder) continue
                val supported = info.supportedTypes.any { it.equals(mime, ignoreCase = true) }
                if (!supported) continue
                val name = info.name
                val isSw = name.startsWith("c2.android.", ignoreCase = true) ||
                    name.startsWith("OMX.google.", ignoreCase = true)
                if (preferSoftware && isSw) return name
                if (!preferSoftware) return name
                if (fallback == null) fallback = name
            }
            fallback
        } catch (_: Exception) {
            null
        }
    }

    private fun writeWavHeader(
        file: File,
        sampleRate: Int,
        channels: Int,
        bitsPerSample: Int,
        pcmDataSize: Long
    ) {
        val blockAlign = channels * (bitsPerSample / 8)
        val byteRate = sampleRate * blockAlign
        val totalDataLen = pcmDataSize + 36
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray(Charsets.US_ASCII))
        header.putInt(totalDataLen.toInt())
        header.put("WAVE".toByteArray(Charsets.US_ASCII))
        header.put("fmt ".toByteArray(Charsets.US_ASCII))
        header.putInt(16)
        header.putShort(1) // PCM
        header.putShort(channels.toShort())
        header.putInt(sampleRate)
        header.putInt(byteRate)
        header.putShort(blockAlign.toShort())
        header.putShort(bitsPerSample.toShort())
        header.put("data".toByteArray(Charsets.US_ASCII))
        header.putInt(pcmDataSize.toInt())

        RandomAccessFile(file, "rw").use { raf ->
            raf.seek(0)
            raf.write(header.array())
        }
    }
}

