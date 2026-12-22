package com.beatofthedrum.alacdecoder

/**
 * Package-local bridge exposing jald's package-private [AlacDecodeUtils] & [AlacFile]
 * so Android's MediaExtractor can demux modern Apple Music / iTunes / HLS-CMAF .m4a
 * containers and feed raw ALAC frames directly into the pure-Java ALAC decoder.
 */
class AlacPacketBridge private constructor(
    private val alacFile: AlacFile,
    val sampleRate: Int,
    val channels: Int,
    val bitsPerSample: Int,
    val bytesPerSample: Int,
    val maxSamplesPerFrame: Int
) {
    fun decodeFrame(packet: ByteArray, dstSamples: IntArray): Int {
        return AlacDecodeUtils.decode_frame(alacFile, packet, dstSamples, dstSamples.size)
    }

    companion object {
        /**
         * Creates an [AlacPacketBridge] from a 24-byte ALACSpecificConfig or a 36-byte
         * 'alac' atom (4B size + 4B 'alac' + 4B version/flags + 24B ALACSpecificConfig).
         */
        fun fromMagicCookie(cookieBytes: ByteArray): AlacPacketBridge? {
            if (cookieBytes.size < 24) return null

            // Locate the 24-byte ALACSpecificConfig payload
            val cfgOffset = when {
                cookieBytes.size == 24 -> 0
                cookieBytes.size >= 36 &&
                    cookieBytes[4] == 'a'.code.toByte() &&
                    cookieBytes[5] == 'l'.code.toByte() &&
                    cookieBytes[6] == 'a'.code.toByte() &&
                    cookieBytes[7] == 'c'.code.toByte() -> 12
                else -> cookieBytes.size - 24
            }

            fun u8(i: Int): Int = cookieBytes[cfgOffset + i].toInt() and 0xFF
            fun u32(i: Int): Int =
                (u8(i) shl 24) or (u8(i + 1) shl 16) or (u8(i + 2) shl 8) or u8(i + 3)

            val maxSamples = u32(0).coerceIn(256, 65536)
            val bits = u8(5)
            val ch = u8(9)
            val sr = u32(20)
            if (bits !in intArrayOf(8, 16, 20, 24, 32) || ch !in 1..2 || sr <= 0) {
                return null
            }

            // AlacDecodeUtils.alac_set_info skips 24 prefix ints and reads the 24-byte config at [24..47]
            val padded = IntArray(48)
            for (i in 0 until 24) {
                padded[24 + i] = u8(i)
            }

            val af = AlacDecodeUtils.create_alac(bits, ch)
            AlacDecodeUtils.alac_set_info(af, padded)
            val bps = ((bits + 7) / 8).coerceIn(1, 3)

            return AlacPacketBridge(
                alacFile = af,
                sampleRate = sr,
                channels = ch,
                bitsPerSample = bits,
                bytesPerSample = bps,
                maxSamplesPerFrame = maxSamples
            )
        }
    }
}

