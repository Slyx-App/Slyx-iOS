// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Разбор AAC без контейнера (ADTS) — частота, каналы, длительность. */
internal object Adts {
    private val SAMPLE_RATES = intArrayOf(
        96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350,
    )

    private val CHANNELS = intArrayOf(0, 1, 2, 3, 4, 5, 6, 8)

    fun matches(head: ByteArray): Boolean {
        if (head.size < 2) return false
        val b0 = head[0].toInt() and 0xFF
        val b1 = head[1].toInt() and 0xFF
        // Syncword: 12 бит единиц (0xFFF), layer = 00 (биты 1-2 байта 1 равны 0)
        return b0 == 0xFF && (b1 and 0xF6) == 0xF0
    }

    fun read(reader: ByteReader, start: Long, out: TagBuilder) {
        reader.seek(start)
        val audioBytes = reader.size - start
        if (audioBytes < 7) return

        var pos = start
        var framesCount = 0
        var totalFrameBytes = 0L
        var firstSampleRate: Int? = null
        var firstChannels: Int? = null

        val maxProbeFrames = minOf(out.limits.maxItems, 500)

        while (pos + 7 <= reader.size && framesCount < maxProbeFrames) {
            reader.seek(pos)
            val b0 = reader.u8()
            val b1 = reader.u8()
            if (b0 != 0xFF || (b1 and 0xF6) != 0xF0) break

            val b2 = reader.u8()
            val b3 = reader.u8()
            val b4 = reader.u8()
            val b5 = reader.u8()

            val srIndex = (b2 shr 2) and 0x0F
            val sampleRate = if (srIndex < SAMPLE_RATES.size) SAMPLE_RATES[srIndex] else null

            val chConfig = ((b2 and 0x01) shl 2) or ((b3 shr 6) and 0x03)
            val channels = if (chConfig < CHANNELS.size) CHANNELS[chConfig] else null

            if (firstSampleRate == null && sampleRate != null) firstSampleRate = sampleRate
            if (firstChannels == null && channels != null) firstChannels = channels

            val frameLength = ((b3 and 0x03) shl 11) or (b4 shl 3) or ((b5 shr 5) and 0x07)
            if (frameLength < 7) break

            totalFrameBytes += frameLength
            framesCount++
            pos += frameLength
        }

        if (framesCount > 0 && firstSampleRate != null && firstSampleRate > 0) {
            out.sampleRate = firstSampleRate
            out.channels = firstChannels

            // Оценка общего числа кадров по средней длине кадра
            val avgFrameLength = totalFrameBytes.toDouble() / framesCount
            val estimatedTotalFrames = if (avgFrameLength > 0) (audioBytes / avgFrameLength).toLong() else framesCount.toLong()
            // В стандарте AAC LC каждый ADTS-кадр содержит 1024 отсчёта
            val totalSamples = estimatedTotalFrames * 1024L
            out.durationMillis = (totalSamples * 1000L) / firstSampleRate
            if (out.durationMillis != null && out.durationMillis!! > 0) {
                out.bitrateKbps = ((audioBytes * 8L) / out.durationMillis!!).toInt()
            }
        }
    }
}

/** Разбор AIFF / AIFC: параметры COMM, теги NAME/AUTH/ANNO и вложенный ID3. */
internal object Aiff {
    fun matches(head: ByteArray): Boolean {
        if (head.size < 12) return false
        if (!Bytes.startsWith(head, 0, "FORM")) return false
        val formType = Bytes.ascii(head, 8, 4)
        return formType == "AIFF" || formType == "AIFC"
    }

    fun read(reader: ByteReader, out: TagBuilder) {
        if (reader.size < 12) return
        var pos = 12L
        var chunks = 0

        while (pos + 8 <= reader.size && chunks++ < out.limits.maxItems) {
            reader.seek(pos)
            val chunkId = reader.ascii(4)
            val chunkSize = reader.u32be()
            val chunkDataPos = pos + 8
            val nextPos = chunkDataPos + chunkSize + (if (chunkSize % 2L != 0L) 1L else 0L)

            when (chunkId) {
                "COMM" -> {
                    if (chunkSize >= 18 && chunkDataPos + 18 <= reader.size) {
                        val channels = reader.u16be()
                        val numSampleFrames = reader.u32be()
                        val sampleSize = reader.u16be()
                        // 80-bit IEEE 754 extended float sample rate (10 байт)
                        val exp = reader.u16be()
                        val mantissa = reader.u64be()
                        val sampleRate = decodeExtendedFloat(exp, mantissa)
                        if (sampleRate != null && sampleRate > 0) {
                            out.sampleRate = sampleRate
                            out.channels = channels
                            out.durationMillis = (numSampleFrames * 1000L) / sampleRate
                            val bytesPerSec = (sampleRate.toLong() * channels * (sampleSize / 8))
                            if (bytesPerSec > 0) {
                                out.bitrateKbps = ((bytesPerSec * 8L) / 1000L).toInt()
                            }
                        }
                    }
                }
                "NAME" -> {
                    val len = minOf(chunkSize, out.limits.maxTextBytes.toLong()).toInt()
                    if (len > 0) out.title(reader.ascii(len))
                }
                "AUTH" -> {
                    val len = minOf(chunkSize, out.limits.maxTextBytes.toLong()).toInt()
                    if (len > 0) out.artist(reader.ascii(len))
                }
                "ANNO" -> {
                    val len = minOf(chunkSize, out.limits.maxTextBytes.toLong()).toInt()
                    if (len > 0) out.comment(reader.ascii(len))
                }
                "ID3 ", "id3 " -> {
                    Id3.readV2(reader, chunkDataPos, out)
                }
            }

            if (nextPos <= pos) break
            pos = nextPos
        }
    }

    /** Декодирует 80-битное число с плавающей запятой IEEE 754 (экспонента 15 бит со смещением 16383). */
    private fun decodeExtendedFloat(exp: Int, mantissa: Long): Int? {
        val exponent = exp and 0x7FFF
        if (exponent == 0 && mantissa == 0L) return 0
        if (exponent == 0x7FFF) return null // NaN / Infinity
        val shift = exponent - 16383 - 63
        val mantissaD = (mantissa ushr 1).toDouble() * 2.0 // положительное значение мантиссы
        var rate = mantissaD
        if (shift > 0) {
            for (i in 0 until shift) rate *= 2.0
        } else if (shift < 0) {
            for (i in 0 until (-shift)) rate /= 2.0
        }
        return rate.toInt().takeIf { it in 1..768_000 }
    }
}
