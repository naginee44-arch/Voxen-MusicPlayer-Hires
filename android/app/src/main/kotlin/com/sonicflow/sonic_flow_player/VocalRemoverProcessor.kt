package com.sonicflow.sonic_flow_player

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/**
 * Native Android Studio Stem Separator supporting 4 offline modes:
 * - "fast_no_vocals"  : Fast (2-3s) Adaptive Mid/Side Phase-Cancel + 165Hz Bass Keeper
 * - "fast_no_music"   : Fast (2-3s) Adaptive Center Vocal Extractor (strips bass & stereo instruments)
 * - "ultra_no_vocals" : Ultra-Clean (8-12s) 2048-pt STFT 75%-Overlap Wiener Soft-Mask + HPSS (Instrumental)
 * - "ultra_no_music"  : Ultra-Clean (8-12s) 2048-pt STFT 75%-Overlap Wiener Soft-Mask + HPSS (Vocals Only)
 */
object VocalRemoverProcessor {

    private class BiquadLowPass(sampleRate: Int, cutoffHz: Double, q: Double = 0.7071) {
        private val b0: Double
        private val b1: Double
        private val b2: Double
        private val a1: Double
        private val a2: Double
        private var z1 = 0.0
        private var z2 = 0.0

        init {
            val w0 = 2.0 * PI * cutoffHz / sampleRate.toDouble()
            val cosW0 = cos(w0)
            val sinW0 = sin(w0)
            val alpha = sinW0 / (2.0 * q)
            val a0 = 1.0 + alpha
            b0 = ((1.0 - cosW0) / 2.0) / a0
            b1 = (1.0 - cosW0) / a0
            b2 = ((1.0 - cosW0) / 2.0) / a0
            a1 = (-2.0 * cosW0) / a0
            a2 = (1.0 - alpha) / a0
        }

        fun process(x: Double): Double {
            val y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    private class BiquadBandStop(sampleRate: Int, centerHz: Double, q: Double = 0.9) {
        private val b0: Double
        private val b1: Double
        private val b2: Double
        private val a1: Double
        private val a2: Double
        private var z1 = 0.0
        private var z2 = 0.0

        init {
            val w0 = 2.0 * PI * centerHz / sampleRate.toDouble()
            val cosW0 = cos(w0)
            val sinW0 = sin(w0)
            val alpha = sinW0 / (2.0 * q)
            val a0 = 1.0 + alpha
            b0 = 1.0 / a0
            b1 = (-2.0 * cosW0) / a0
            b2 = 1.0 / a0
            a1 = (-2.0 * cosW0) / a0
            a2 = (1.0 - alpha) / a0
        }

        fun process(x: Double): Double {
            val y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    /** Fast in-place Radix-2 Cooley-Tukey FFT with precomputed twiddle factors. */
    private class Radix2Fft(val n: Int) {
        private val bitRev = IntArray(n)
        private val cosTable = DoubleArray(n / 2)
        private val sinTable = DoubleArray(n / 2)

        init {
            val bits = Integer.numberOfTrailingZeros(n)
            for (i in 0 until n) {
                var x = i
                var r = 0
                for (b in 0 until bits) {
                    r = (r shl 1) or (x and 1)
                    x = x shr 1
                }
                bitRev[i] = r
            }
            for (i in 0 until n / 2) {
                val angle = -2.0 * PI * i / n
                cosTable[i] = cos(angle)
                sinTable[i] = sin(angle)
            }
        }

        fun transform(re: DoubleArray, im: DoubleArray, inverse: Boolean) {
            for (i in 0 until n) {
                val j = bitRev[i]
                if (i < j) {
                    val tr = re[i]; re[i] = re[j]; re[j] = tr
                    val ti = im[i]; im[i] = im[j]; im[j] = ti
                }
            }
            var size = 2
            while (size <= n) {
                val half = size shr 1
                val step = n / size
                var i = 0
                while (i < n) {
                    var k = 0
                    for (j in i until i + half) {
                        val wr = cosTable[k]
                        val wi = if (inverse) -sinTable[k] else sinTable[k]
                        val xr = re[j + half]
                        val xi = im[j + half]
                        val tr = xr * wr - xi * wi
                        val ti = xr * wi + xi * wr
                        re[j + half] = re[j] - tr
                        im[j + half] = im[j] - ti
                        re[j] += tr
                        im[j] += ti
                        k += step
                    }
                    i += size
                }
                size = size shl 1
            }
            if (inverse) {
                val invN = 1.0 / n
                for (i in 0 until n) {
                    re[i] *= invN
                    im[i] *= invN
                }
            }
        }
    }

    /** Streaming 2048-pt 75%-overlap STFT Wiener + Harmonic/Percussive Stem Separator. */
    private class UltraStftSeparator(
        sampleRate: Int,
        private val isolateVocals: Boolean
    ) {
        private val n = 2048
        private val hop = 512
        private val bins = n / 2 + 1 // 1025
        private val ringSize = 9
        private val centerLag = ringSize / 2 // 4 frames lookahead for HPSS

        private val fft = Radix2Fft(n)
        private val window = DoubleArray(n) { i ->
            sqrt(0.5 * (1.0 - cos(2.0 * PI * i / n)))
        }
        private val vocalFreqWeight = DoubleArray(bins)

        // Input & output overlap-add buffers
        private val inL = DoubleArray(n)
        private val inR = DoubleArray(n)
        private var inFill = 0
        private val olaL = DoubleArray(n)
        private val olaR = DoubleArray(n)

        // 9-frame circular spectral buffer for temporal HPSS smoothing
        private val ringReL = Array(ringSize) { DoubleArray(bins) }
        private val ringImL = Array(ringSize) { DoubleArray(bins) }
        private val ringReR = Array(ringSize) { DoubleArray(bins) }
        private val ringImR = Array(ringSize) { DoubleArray(bins) }
        private val ringMagM = Array(ringSize) { DoubleArray(bins) }
        private val ringMagS = Array(ringSize) { DoubleArray(bins) }
        private var ringHead = 0
        private var framesPushed = 0

        // Scratch arrays (zero per-frame allocations!)
        private val tmpReL = DoubleArray(n)
        private val tmpImL = DoubleArray(n)
        private val tmpReR = DoubleArray(n)
        private val tmpImR = DoubleArray(n)
        private val rawMask = DoubleArray(bins)
        private val smoothMask = DoubleArray(bins)
        private val pcmOut = ByteArray(hop * 4)

        init {
            val binHz = sampleRate.toDouble() / n.toDouble()
            for (k in 0 until bins) {
                val f = k * binHz
                vocalFreqWeight[k] = when {
                    f < 125.0 -> 0.0
                    f < 210.0 -> (f - 125.0) / 85.0
                    f <= 5600.0 -> 1.0
                    f < 9200.0 -> 1.0 - ((f - 5600.0) / 3600.0) * 0.72
                    else -> 0.28
                }
            }
        }

        fun feedStereoSample(l: Double, r: Double, fos: BufferedOutputStream): Long {
            inL[inFill] = l
            inR[inFill] = r
            inFill++
            if (inFill < n) return 0L

            val written = processFrame(fos)
            // Shift input buffer left by hop (512)
            System.arraycopy(inL, hop, inL, 0, n - hop)
            System.arraycopy(inR, hop, inR, 0, n - hop)
            inFill = n - hop
            return written
        }

        fun flush(fos: BufferedOutputStream): Long {
            var written = 0L
            for (i in 0 until centerLag + 2) {
                for (j in inFill until n) {
                    inL[j] = 0.0
                    inR[j] = 0.0
                }
                written += processFrame(fos)
                System.arraycopy(inL, hop, inL, 0, n - hop)
                System.arraycopy(inR, hop, inR, 0, n - hop)
                inFill = n - hop
            }
            return written
        }

        private fun processFrame(fos: BufferedOutputStream): Long {
            for (i in 0 until n) {
                val w = window[i]
                tmpReL[i] = inL[i] * w
                tmpImL[i] = 0.0
                tmpReR[i] = inR[i] * w
                tmpImR[i] = 0.0
            }
            fft.transform(tmpReL, tmpImL, false)
            fft.transform(tmpReR, tmpImR, false)

            val slot = ringHead
            val sReL = ringReL[slot]
            val sImL = ringImL[slot]
            val sReR = ringReR[slot]
            val sImR = ringImR[slot]
            val sMagM = ringMagM[slot]
            val sMagS = ringMagS[slot]

            for (k in 0 until bins) {
                val rl = tmpReL[k]; val il = tmpImL[k]
                val rr = tmpReR[k]; val ir = tmpImR[k]
                sReL[k] = rl; sImL[k] = il
                sReR[k] = rr; sImR[k] = ir
                val mr = (rl + rr) * 0.5; val mi = (il + ir) * 0.5
                val sr = (rl - rr) * 0.5; val si = (il - ir) * 0.5
                sMagM[k] = sqrt(mr * mr + mi * mi)
                sMagS[k] = sqrt(sr * sr + si * si)
            }

            ringHead = (ringHead + 1) % ringSize
            framesPushed++
            if (framesPushed <= centerLag) return 0L

            // Synthesize the center frame of the 9-frame HPSS window
            val cIdx = (ringHead - 1 - centerLag + ringSize * 2) % ringSize
            val cReL = ringReL[cIdx]
            val cImL = ringImL[cIdx]
            val cReR = ringReR[cIdx]
            val cImR = ringImR[cIdx]
            val cMagM = ringMagM[cIdx]
            val cMagS = ringMagS[cIdx]

            val availFrames = framesPushed.coerceAtMost(ringSize)
            for (k in 0 until bins) {
                val wFreq = vocalFreqWeight[k]
                if (wFreq <= 0.001) {
                    rawMask[k] = 0.0
                    continue
                }
                // Temporal harmonic average across ring frames
                var hSum = 0.0
                for (t in 0 until availFrames) {
                    hSum += ringMagM[t][k]
                }
                val hVal = hSum / availFrames

                // Spectral percussive average across neighboring bins [k-4..k+4]
                val lo = (k - 4).coerceAtLeast(0)
                val hi = (k + 4).coerceAtMost(bins - 1)
                var pSum = 0.0
                for (b in lo..hi) {
                    pSum += cMagM[b]
                }
                val pVal = pSum / (hi - lo + 1)

                val h2 = hVal * hVal
                val p2 = pVal * pVal
                val harmMask = h2 / (h2 + p2 + 1e-12)

                val m2 = cMagM[k] * cMagM[k]
                val sScaled = cMagS[k] * (if (isolateVocals) 1.65 else 1.45)
                val s2 = sScaled * sScaled
                val centerMask = m2 / (m2 + s2 + 1e-12)

                rawMask[k] = (wFreq * centerMask * (0.28 + 0.72 * harmMask)).coerceIn(0.0, 1.0)
            }

            // Smooth mask across adjacent frequency bins to eliminate musical noise
            smoothMask[0] = rawMask[0]
            smoothMask[bins - 1] = rawMask[bins - 1]
            for (k in 1 until bins - 1) {
                smoothMask[k] = 0.25 * rawMask[k - 1] + 0.50 * rawMask[k] + 0.25 * rawMask[k + 1]
            }

            // Apply soft Wiener mask & reconstruct Hermitian-symmetric spectrum
            for (k in 0 until bins) {
                val vm = smoothMask[k]
                val outRL: Double
                val outIL: Double
                val outRR: Double
                val outIR: Double

                if (isolateVocals) {
                    // Cut music -> keep only harmonic center vocals!
                    val gain = (vm * vm * 1.18).coerceIn(0.0, 1.25)
                    val mr = (cReL[k] + cReR[k]) * 0.5
                    val mi = (cImL[k] + cImR[k]) * 0.5
                    outRL = mr * gain
                    outIL = mi * gain
                    outRR = mr * gain
                    outIR = mi * gain
                } else {
                    // Cut vocals -> preserve stereo instruments, drums & full bass!
                    val keep = (1.0 - vm * 0.96).coerceIn(0.03, 1.0)
                    outRL = cReL[k] * keep
                    outIL = cImL[k] * keep
                    outRR = cReR[k] * keep
                    outIR = cImR[k] * keep
                }

                tmpReL[k] = outRL; tmpImL[k] = outIL
                tmpReR[k] = outRR; tmpImR[k] = outIR
                if (k > 0 && k < n / 2) {
                    val mirror = n - k
                    tmpReL[mirror] = outRL; tmpImL[mirror] = -outIL
                    tmpReR[mirror] = outRR; tmpImR[mirror] = -outIR
                }
            }

            fft.transform(tmpReL, tmpImL, true)
            fft.transform(tmpReR, tmpImR, true)

            // Overlap-add with synthesis sqrt-Hann / 2.0 (exact unity gain for 75% overlap!)
            for (i in 0 until n) {
                val w = window[i] * 0.5
                olaL[i] += tmpReL[i] * w
                olaR[i] += tmpReR[i] * w
            }

            var wp = 0
            for (i in 0 until hop) {
                val sl = (tanh(olaL[i] * 1.05) * 32200.0).toInt().coerceIn(-32767, 32767)
                val sr = (tanh(olaR[i] * 1.05) * 32200.0).toInt().coerceIn(-32767, 32767)
                pcmOut[wp++] = (sl and 0xFF).toByte()
                pcmOut[wp++] = ((sl shr 8) and 0xFF).toByte()
                pcmOut[wp++] = (sr and 0xFF).toByte()
                pcmOut[wp++] = ((sr shr 8) and 0xFF).toByte()
            }
            fos.write(pcmOut, 0, wp)

            // Shift OLA buffer left by hop and zero tail
            System.arraycopy(olaL, hop, olaL, 0, n - hop)
            System.arraycopy(olaR, hop, olaR, 0, n - hop)
            for (i in n - hop until n) {
                olaL[i] = 0.0
                olaR[i] = 0.0
            }
            return wp.toLong()
        }
    }

    fun processTrack(
        context: Context,
        inputPath: String,
        mode: String = "fast_no_vocals",
        onProgress: ((Int) -> Unit)? = null
    ): String? {
        val srcFile = File(inputPath)
        if (!srcFile.exists()) return null

        val isUltra = mode.startsWith("ultra_")
        val isolateVocals = mode.endsWith("_no_music")

        val cacheDir = File(context.cacheDir, "voxen_stems").apply { mkdirs() }
        val key = "${mode}_${srcFile.absolutePath}_${srcFile.lastModified()}_${srcFile.length()}"
            .hashCode().toUInt().toString(16)
        val outFile = File(cacheDir, "stem_${mode}_$key.wav")
        if (outFile.exists() && outFile.length() > 4096) {
            onProgress?.invoke(100)
            return outFile.absolutePath
        }

        // Keep cache tidy (max 6 cached stems to save phone storage)
        val existing = cacheDir.listFiles()?.sortedByDescending { it.lastModified() } ?: emptyList()
        if (existing.size >= 6) {
            existing.drop(5).forEach { try { it.delete() } catch (_: Exception) {} }
        }

        val tmpFile = File(cacheDir, "tmp_$key.wav")
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        var fos: BufferedOutputStream? = null

        try {
            extractor.setDataSource(inputPath)
            var audioTrackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    format = f
                    break
                }
            }
            if (audioTrackIndex < 0 || format == null) return null

            extractor.selectTrack(audioTrackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: return null
            var sampleRate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else 44100
            var channels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else 2
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION)
            } else 0L

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            fos = BufferedOutputStream(FileOutputStream(tmpFile), 65536)
            fos.write(ByteArray(44))

            var lpfL = BiquadLowPass(sampleRate, 165.0)
            var lpfR = BiquadLowPass(sampleRate, 165.0)
            var airLpfL = BiquadLowPass(sampleRate, 7800.0)
            var airLpfR = BiquadLowPass(sampleRate, 7800.0)
            var monoNotch = BiquadBandStop(sampleRate, 1400.0, 0.7)
            var ultraSep = if (isUltra) UltraStftSeparator(sampleRate, isolateVocals) else null

            var midEnv = 0.0
            var sideEnv = 0.0
            val envAlpha = 0.0025

            var totalPcmBytes = 0L
            var lastReportedPct = -1
            val bufferInfo = MediaCodec.BufferInfo()
            var sawInputEos = false
            var sawOutputEos = false
            var outBytes = ByteArray(16384)

            onProgress?.invoke(1)

            while (!sawOutputEos) {
                if (!sawInputEos) {
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val sampleSize = extractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                sawInputEos = true
                            } else {
                                codec.queueInputBuffer(inIdx, 0, sampleSize, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                }

                val outIdx = codec.dequeueOutputBuffer(bufferInfo, 10_000)
                when {
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val newFmt = codec.outputFormat
                        if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                        lpfL = BiquadLowPass(sampleRate, 165.0)
                        lpfR = BiquadLowPass(sampleRate, 165.0)
                        airLpfL = BiquadLowPass(sampleRate, 7800.0)
                        airLpfR = BiquadLowPass(sampleRate, 7800.0)
                        monoNotch = BiquadBandStop(sampleRate, 1400.0, 0.7)
                        if (isUltra) {
                            ultraSep = UltraStftSeparator(sampleRate, isolateVocals)
                        }
                    }
                    outIdx >= 0 -> {
                        val outBuf = codec.getOutputBuffer(outIdx)
                        if (outBuf != null && bufferInfo.size > 0) {
                            if (durationUs > 0) {
                                val pct = ((bufferInfo.presentationTimeUs * 98L) / durationUs)
                                    .toInt()
                                    .coerceIn(1, 98)
                                if (pct != lastReportedPct && pct - lastReportedPct >= 2) {
                                    lastReportedPct = pct
                                    onProgress?.invoke(pct)
                                }
                            }

                            outBuf.position(bufferInfo.offset)
                            outBuf.limit(bufferInfo.offset + bufferInfo.size)
                            val shortBuf = outBuf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                            val sampleCount = shortBuf.remaining()

                            if (isUltra && ultraSep != null) {
                                if (channels >= 2) {
                                    val frames = sampleCount / channels
                                    for (f in 0 until frames) {
                                        val l = shortBuf.get(f * channels).toDouble() / 32768.0
                                        val r = shortBuf.get(f * channels + 1).toDouble() / 32768.0
                                        totalPcmBytes += ultraSep.feedStereoSample(l, r, fos)
                                    }
                                } else {
                                    for (i in 0 until sampleCount) {
                                        val s = shortBuf.get(i).toDouble() / 32768.0
                                        totalPcmBytes += ultraSep.feedStereoSample(s, s, fos)
                                    }
                                }
                            } else if (channels >= 2) {
                                val frames = sampleCount / channels
                                val neededBytes = frames * 4
                                if (outBytes.size < neededBytes) {
                                    outBytes = ByteArray(neededBytes)
                                }
                                var writePos = 0
                                for (f in 0 until frames) {
                                    val l = shortBuf.get(f * channels).toDouble() / 32768.0
                                    val r = shortBuf.get(f * channels + 1).toDouble() / 32768.0

                                    val lLo = lpfL.process(l)
                                    val rLo = lpfR.process(r)
                                    val lBand = airLpfL.process(l) - lLo
                                    val rBand = airLpfR.process(r) - rLo
                                    val lAir = l - (lLo + lBand)
                                    val rAir = r - (rLo + rBand)

                                    val mid = (lBand + rBand) * 0.5
                                    val side = (lBand - rBand) * 0.5

                                    midEnv += envAlpha * (abs(mid) - midEnv)
                                    sideEnv += envAlpha * (abs(side) - sideEnv)
                                    val centerRatio = midEnv / (midEnv + sideEnv + 1e-6)

                                    val rawOutL: Double
                                    val rawOutR: Double
                                    if (isolateVocals) {
                                        // Fast No-Music (Vocals Only): keep center vocal band, suppress bass & sides
                                        val gate = (centerRatio * 1.45).coerceIn(0.10, 1.20)
                                        val v = mid * gate * 1.25
                                        rawOutL = v + lLo * 0.06
                                        rawOutR = v + rLo * 0.06
                                    } else {
                                        // Fast No-Vocals (Instrumental): cancel center vocals, keep full bass & sides
                                        val midKeep = (0.14 - (centerRatio * 0.12)).coerceIn(0.02, 0.14)
                                        rawOutL = lLo * 1.06 + (side * 1.32 + mid * midKeep) + lAir * 0.72
                                        rawOutR = rLo * 1.06 + (-side * 1.32 + mid * midKeep) + rAir * 0.72
                                    }

                                    val limL = (tanh(rawOutL * 1.05) * 32200.0).toInt().coerceIn(-32767, 32767)
                                    val limR = (tanh(rawOutR * 1.05) * 32200.0).toInt().coerceIn(-32767, 32767)

                                    outBytes[writePos++] = (limL and 0xFF).toByte()
                                    outBytes[writePos++] = ((limL shr 8) and 0xFF).toByte()
                                    outBytes[writePos++] = (limR and 0xFF).toByte()
                                    outBytes[writePos++] = ((limR shr 8) and 0xFF).toByte()
                                }
                                fos.write(outBytes, 0, writePos)
                                totalPcmBytes += writePos
                            } else {
                                val neededBytes = sampleCount * 4
                                if (outBytes.size < neededBytes) {
                                    outBytes = ByteArray(neededBytes)
                                }
                                var writePos = 0
                                for (i in 0 until sampleCount) {
                                    val s = shortBuf.get(i).toDouble() / 32768.0
                                    val processed = if (isolateVocals) {
                                        s - monoNotch.process(s)
                                    } else {
                                        monoNotch.process(s)
                                    }
                                    val filtered = (tanh(processed * 1.1) * 32200.0)
                                        .toInt()
                                        .coerceIn(-32767, 32767)
                                    val lo = (filtered and 0xFF).toByte()
                                    val hi = ((filtered shr 8) and 0xFF).toByte()
                                    outBytes[writePos++] = lo
                                    outBytes[writePos++] = hi
                                    outBytes[writePos++] = lo
                                    outBytes[writePos++] = hi
                                }
                                fos.write(outBytes, 0, writePos)
                                totalPcmBytes += writePos
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            sawOutputEos = true
                        }
                    }
                }
            }

            if (isUltra && ultraSep != null) {
                totalPcmBytes += ultraSep.flush(fos)
            }

            fos.flush()
            fos.close()
            fos = null

            if (totalPcmBytes <= 0L) {
                tmpFile.delete()
                return null
            }

            writeWavHeader(tmpFile, sampleRate, 2, totalPcmBytes)
            if (outFile.exists()) outFile.delete()
            tmpFile.renameTo(outFile)
            onProgress?.invoke(100)
            return outFile.absolutePath
        } catch (_: Exception) {
            try { tmpFile.delete() } catch (_: Exception) {}
            return null
        } finally {
            try { fos?.close() } catch (_: Exception) {}
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun writeWavHeader(file: File, sampleRate: Int, channels: Int, pcmDataSize: Long) {
        val byteRate = sampleRate * channels * 2
        val blockAlign = channels * 2
        val chunkSize = (36L + pcmDataSize).toInt()
        val dataSize = pcmDataSize.toInt()

        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray(Charsets.US_ASCII))
            putInt(chunkSize)
            put("WAVE".toByteArray(Charsets.US_ASCII))
            put("fmt ".toByteArray(Charsets.US_ASCII))
            putInt(16)
            putShort(1)
            putShort(channels.toShort())
            putInt(sampleRate)
            putInt(byteRate)
            putShort(blockAlign.toShort())
            putShort(16)
            put("data".toByteArray(Charsets.US_ASCII))
            putInt(dataSize)
        }.array()

        RandomAccessFile(file, "rw").use { raf ->
            raf.seek(0)
            raf.write(header)
        }
    }
}
