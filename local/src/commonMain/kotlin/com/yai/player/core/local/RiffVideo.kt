// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** RIFF: WAV (формат, длительность, теги LIST/INFO, вложенный ID3) и AVI (длительность). */
internal object Riff {
    /** @return формат: WAV или AVI; null — другой вид RIFF */
    fun read(reader: ByteReader, out: TagBuilder): MediaFormat? {
        if (reader.size < 12) return null
        reader.seek(8)
        return when (reader.ascii(4)) {
            "WAVE" -> {
                wave(reader, out)
                MediaFormat.WAV
            }
            "AVI " -> {
                avi(reader, out)
                MediaFormat.AVI
            }
            else -> null
        }
    }

    private fun wave(reader: ByteReader, out: TagBuilder) {
        var pos = 12L
        var byteRate = 0L
        var dataBytes = -1L
        var chunks = 0
        while (pos + 8 <= reader.size && chunks++ < out.limits.maxItems) {
            reader.seek(pos)
            val id = reader.ascii(4)
            var size = reader.u32le()
            val body = pos + 8
            if (body + size > reader.size) {
                // последний блок обрезан (или размер data не дописан): берём до конца файла
                if (id != "data") out.damaged = true
                size = reader.size - body
            }
            when (id) {
                "fmt " -> if (size >= 16) {
                    reader.skip(2)
                    out.channels = reader.u16le()
                    out.sampleRate = reader.u32le().toInt()
                    byteRate = reader.u32le()
                }
                "data" -> dataBytes = size
                "LIST" -> if (size >= 4 && reader.ascii(4) == "INFO") info(reader, body + 4, body + size, out)
                "id3 ", "ID3 " -> Id3.readV2(reader, body, out)
            }
            pos = body + size + (size and 1) // блоки выравниваются по чётной границе
        }
        if (byteRate > 0 && dataBytes > 0) {
            out.durationMillis = dataBytes * 1000 / byteRate
            out.bitrateKbps = (byteRate * 8 / 1000).toInt()
        }
    }

    private fun info(reader: ByteReader, start: Long, end: Long, out: TagBuilder) {
        var pos = start
        var guard = 0
        while (pos + 8 <= end && guard++ < 1000) {
            reader.seek(pos)
            val id = reader.ascii(4)
            val size = reader.u32le()
            if (pos + 8 + size > end) {
                out.damaged = true
                return
            }
            if (size in 1..out.limits.maxTextBytes.toLong()) {
                val raw = reader.bytes(size, out.limits.maxTextBytes)
                var length = raw.size
                while (length > 0 && raw[length - 1] == 0.toByte()) length--
                val text = TextDecoding.legacy(raw, 0, length, out.legacyCharset)
                when (id) {
                    "INAM" -> out.title(text)
                    "IART" -> out.artist(text)
                    "IPRD" -> out.album(text)
                    "ICRD" -> out.year(text)
                    "IGNR" -> out.genre(text)
                    "ITRK", "IPRT" -> out.track(text)
                    "ICMT" -> out.comment(text)
                    "IMUS" -> out.composer(text)
                }
            }
            pos += 8 + size + (size and 1)
        }
    }

    /** AVI: главный заголовок avih — микросекунды на кадр и число кадров. */
    private fun avi(reader: ByteReader, out: TagBuilder) {
        var pos = 12L
        var chunks = 0
        while (pos + 12 <= reader.size && chunks++ < 64) {
            reader.seek(pos)
            val id = reader.ascii(4)
            val size = reader.u32le()
            if (id == "LIST" && reader.ascii(4) == "hdrl") {
                if (reader.remaining() >= 8 + 20 && reader.ascii(4) == "avih") {
                    reader.skip(4)
                    val microsPerFrame = reader.u32le()
                    reader.skip(12)
                    val frames = reader.u32le()
                    if (microsPerFrame > 0 && frames > 0) out.durationMillis = microsPerFrame * frames / 1000
                }
                return
            }
            pos += 8 + size + (size and 1)
        }
    }
}

/** Matroska / WebM: длительность из Segment/Info, вид — по наличию видеодорожки. */
internal object Matroska {
    private const val ID_EBML = 0x1A45DFA3L
    private const val ID_SEGMENT = 0x18538067L
    private const val ID_INFO = 0x1549A966L
    private const val ID_TRACKS = 0x1654AE6BL
    private const val ID_CLUSTER = 0x1F43B675L
    private const val ID_TIMECODE_SCALE = 0x2AD7B1L
    private const val ID_DURATION = 0x4489L
    private const val ID_TITLE = 0x7BA9L
    private const val ID_TRACK_ENTRY = 0xAEL
    private const val ID_TRACK_TYPE = 0x83L

    /** Идентификатор элемента: 1–4 байта, старшие нули первого байта задают длину. */
    private fun id(reader: ByteReader): Long {
        val first = reader.u8()
        val length = when {
            first and 0x80 != 0 -> 1
            first and 0x40 != 0 -> 2
            first and 0x20 != 0 -> 3
            first and 0x10 != 0 -> 4
            else -> throw TagFormatException("Bad EBML id")
        }
        var value = first.toLong()
        for (i in 1 until length) value = (value shl 8) or reader.u8().toLong()
        return value
    }

    /** Размер элемента: 1–8 байт; −1 — размер неизвестен (потоковая запись). */
    private fun size(reader: ByteReader): Long {
        val first = reader.u8()
        var length = 1
        var mask = 0x80
        while (length <= 8 && first and mask == 0) {
            mask = mask shr 1
            length++
        }
        if (length > 8) throw TagFormatException("Bad EBML size")
        var value = (first and (mask - 1)).toLong()
        var allOnes = value == (mask - 1).toLong()
        for (i in 1 until length) {
            val b = reader.u8()
            if (b != 0xFF) allOnes = false
            value = (value shl 8) or b.toLong()
        }
        return if (allOnes) -1 else value
    }

    /** @return вид: видео, если есть видеодорожка; null — это не Matroska */
    fun read(reader: ByteReader, out: TagBuilder): MediaKind? {
        reader.seek(0)
        if (id(reader) != ID_EBML) return null
        val headerSize = size(reader)
        if (headerSize < 0 || reader.position + headerSize > reader.size) return null
        reader.skip(headerSize)
        if (reader.remaining() < 8 || id(reader) != ID_SEGMENT) return MediaKind.VIDEO
        val segmentSize = size(reader)
        val segmentEnd = if (segmentSize < 0) reader.size else minOf(reader.size, reader.position + segmentSize)

        var scale = 1_000_000L
        var duration = 0.0
        var hasVideo = false
        var hasAudio = false
        var sawInfo = false
        var sawTracks = false
        var elements = 0
        while (reader.position + 2 <= segmentEnd && elements++ < 2000 && !(sawInfo && sawTracks)) {
            val elementId = id(reader)
            val elementSize = size(reader)
            if (elementId == ID_CLUSTER || elementSize < 0) break // дальше идут сами данные
            val end = reader.position + elementSize
            if (end > segmentEnd) {
                out.damaged = true
                break
            }
            when (elementId) {
                ID_INFO -> {
                    sawInfo = true
                    var guard = 0
                    while (reader.position + 2 <= end && guard++ < 200) {
                        val childId = id(reader)
                        val childSize = size(reader)
                        if (childSize < 0 || reader.position + childSize > end) break
                        val childEnd = reader.position + childSize
                        when (childId) {
                            ID_TIMECODE_SCALE -> if (childSize in 1..8) {
                                var v = 0L
                                for (i in 0 until childSize.toInt()) v = (v shl 8) or reader.u8().toLong()
                                if (v > 0) scale = v
                            }
                            ID_DURATION -> duration = when (childSize) {
                                4L -> Float.fromBits(reader.u32be().toInt()).toDouble()
                                8L -> Double.fromBits(reader.u64be())
                                else -> 0.0
                            }
                            ID_TITLE -> if (childSize in 1..out.limits.maxTextBytes.toLong()) {
                                out.title(TextDecoding.utf8(reader.bytes(childSize, out.limits.maxTextBytes)))
                            }
                        }
                        reader.seek(childEnd)
                    }
                }
                ID_TRACKS -> {
                    sawTracks = true
                    var guard = 0
                    while (reader.position + 2 <= end && guard++ < 200) {
                        val entryId = id(reader)
                        val entrySize = size(reader)
                        if (entrySize < 0 || reader.position + entrySize > end) break
                        val entryEnd = reader.position + entrySize
                        if (entryId == ID_TRACK_ENTRY) {
                            var inner = 0
                            while (reader.position + 2 <= entryEnd && inner++ < 200) {
                                val fieldId = id(reader)
                                val fieldSize = size(reader)
                                if (fieldSize < 0 || reader.position + fieldSize > entryEnd) break
                                val fieldEnd = reader.position + fieldSize
                                if (fieldId == ID_TRACK_TYPE && fieldSize >= 1) {
                                    when (reader.u8()) {
                                        1 -> hasVideo = true
                                        2 -> hasAudio = true
                                    }
                                }
                                reader.seek(fieldEnd)
                            }
                        }
                        reader.seek(entryEnd)
                    }
                }
            }
            reader.seek(end)
        }
        if (duration > 0.0 && duration.isFinite()) {
            val millis = duration * scale / 1_000_000.0
            if (millis > 0 && millis < 1e12) out.durationMillis = millis.toLong()
        }
        return if (hasAudio && !hasVideo) MediaKind.AUDIO else MediaKind.VIDEO
    }
}

/** MPEG-TS: распознаётся по байту синхронизации 0x47 каждые 188 (или 192, 204) байт. Длительность по PCR. */
internal object MpegTs {
    fun matches(head: ByteArray): Boolean {
        for (packet in intArrayOf(188, 192, 204)) {
            for (offset in intArrayOf(0, 4)) {
                if (offset + packet * 3 >= head.size) continue
                var ok = true
                for (k in 0 until 4) if (Bytes.u8(head, offset + packet * k) != 0x47) ok = false
                if (ok) return true
            }
        }
        return false
    }

    /**
     * Определяет длительность MPEG-TS по разнице меток времени PCR в начале и в конце файла.
     * Большие файлы не читаются целиком — считываются только начальный и конечный блоки по 128 КБ.
     * Учитывает возможное 33-битное переполнение счётчика PCR (90 кГц).
     *
     * @return длительность в миллисекундах или null, если метки не найдены или файл повреждён
     */
    fun readDuration(source: ByteSource): Long? {
        if (source.size < 188L * 4) return null

        val packetSize = detectPacketSize(source) ?: return null
        val chunkSize = minOf(source.size, 128 * 1024L).toInt()

        // 1. Поиск первого PCR в начале файла
        val headBuf = ByteArray(chunkSize)
        val headRead = source.read(0L, headBuf, 0, chunkSize)
        if (headRead < packetSize) return null
        val (firstPcr, pcrPid) = findFirstPcr(headBuf, headRead, packetSize) ?: return null

        // 2. Поиск последнего PCR в конце файла
        val tailPos = maxOf(0L, source.size - chunkSize)
        val tailBuf = ByteArray(chunkSize)
        val tailRead = source.read(tailPos, tailBuf, 0, chunkSize)
        if (tailRead < packetSize) return null
        val lastPcr = findLastPcr(tailBuf, tailRead, packetSize, pcrPid) ?: return null

        // 3. Расчёт разницы с учётом 33-битного переполнения (2^33 / 90000 = ~95443 с)
        val deltaPcr = if (lastPcr >= firstPcr) {
            lastPcr - firstPcr
        } else {
            (lastPcr + (1L shl 33)) - firstPcr
        }

        if (deltaPcr <= 0) return null
        val durationMs = (deltaPcr * 1000L) / 90_000L
        // Ограничение разумной длительности (до 7 суток)
        return durationMs.takeIf { it in 1L..(7L * 24 * 3600 * 1000L) }
    }

    private fun detectPacketSize(source: ByteSource): Int? {
        val probeSize = minOf(source.size, 4096L).toInt()
        val buf = ByteArray(probeSize)
        val n = source.read(0L, buf, 0, probeSize)
        if (n < 188 * 3) return null

        for (size in intArrayOf(188, 192, 204)) {
            for (offset in 0 until minOf(size, n - size * 2)) {
                if (buf[offset] == 0x47.toByte() &&
                    buf[offset + size] == 0x47.toByte() &&
                    buf[offset + size * 2] == 0x47.toByte()
                ) {
                    return size
                }
            }
        }
        return null
    }

    private fun findFirstPcr(buf: ByteArray, length: Int, packetSize: Int): Pair<Long, Int>? {
        var pos = 0
        while (pos + packetSize <= length) {
            if (buf[pos] == 0x47.toByte()) {
                val pcr = extractPcr(buf, pos)
                if (pcr != null) return pcr
                pos += packetSize
            } else {
                pos++
            }
        }
        return null
    }

    private fun findLastPcr(buf: ByteArray, length: Int, packetSize: Int, targetPid: Int): Long? {
        var pos = (length - packetSize)
        while (pos >= 0) {
            if (buf[pos] == 0x47.toByte()) {
                val pcr = extractPcr(buf, pos)
                if (pcr != null && (pcr.second == targetPid || targetPid == -1)) {
                    return pcr.first
                }
            }
            pos--
        }
        return null
    }

    private fun extractPcr(buf: ByteArray, packetOffset: Int): Pair<Long, Int>? {
        val b1 = buf[packetOffset + 1].toInt() and 0xFF
        val b2 = buf[packetOffset + 2].toInt() and 0xFF
        val pid = ((b1 and 0x1F) shl 8) or b2
        if (pid == 0x1FFF) return null // Null packet

        val b3 = buf[packetOffset + 3].toInt() and 0xFF
        val afc = (b3 shr 4) and 0x03
        if (afc != 2 && afc != 3) return null // Нет поля адаптации

        val afLength = buf[packetOffset + 4].toInt() and 0xFF
        if (afLength < 7) return null // Слишком короткое поле адаптации

        val flags = buf[packetOffset + 5].toInt() and 0xFF
        if ((flags and 0x10) == 0) return null // Флаг PCR не установлен

        // 33 бита pcr_base
        val p0 = buf[packetOffset + 6].toLong() and 0xFFL
        val p1 = buf[packetOffset + 7].toLong() and 0xFFL
        val p2 = buf[packetOffset + 8].toLong() and 0xFFL
        val p3 = buf[packetOffset + 9].toLong() and 0xFFL
        val p4 = buf[packetOffset + 10].toLong() and 0xFFL

        val pcrBase = (p0 shl 25) or (p1 shl 17) or (p2 shl 9) or (p3 shl 1) or ((p4 and 0x80L) shr 7)
        return pcrBase to pid
    }
}
