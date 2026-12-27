// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Стандартные жанры ID3v1 (0–79) и расширение Winamp (80–125). */
internal object Id3Genres {
    private val names = arrayOf(
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop", "Jazz", "Metal",
        "New Age", "Oldies", "Other", "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial",
        "Alternative", "Ska", "Death Metal", "Pranks", "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk",
        "Fusion", "Trance", "Classical", "Instrumental", "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise",
        "AlternRock", "Bass", "Soul", "Punk", "Space", "Meditative", "Instrumental Pop", "Instrumental Rock", "Ethnic", "Gothic",
        "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk", "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta",
        "Top 40", "Christian Rap", "Pop/Funk", "Jungle", "Native American", "Cabaret", "New Wave", "Psychadelic", "Rave", "Showtunes",
        "Trailer", "Lo-Fi", "Tribal", "Acid Punk", "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock",
        "Folk", "Folk-Rock", "National Folk", "Swing", "Fast Fusion", "Bebob", "Latin", "Revival", "Celtic", "Bluegrass",
        "Avantgarde", "Gothic Rock", "Progressive Rock", "Psychedelic Rock", "Symphonic Rock", "Slow Rock", "Big Band", "Chorus", "Easy Listening", "Acoustic",
        "Humour", "Speech", "Chanson", "Opera", "Chamber Music", "Sonata", "Symphony", "Booty Bass", "Primus", "Porn Groove",
        "Satire", "Slow Jam", "Club", "Tango", "Samba", "Folklore", "Ballad", "Power Ballad", "Rhythmic Soul", "Freestyle",
        "Duet", "Punk Rock", "Drum Solo", "A capella", "Euro-House", "Dance Hall",
    )

    fun name(index: Int): String? = names.getOrNull(index)

    /** «(17)», «17», «(17)Rock», «(4)(17)» → название; обычный текст возвращается как есть. */
    fun resolve(raw: String): String {
        val s = raw.trim()
        if (s.isEmpty()) return s
        if (s.all { it in '0'..'9' }) return s.toIntOrNull()?.let(::name) ?: s
        if (s[0] == '(') {
            val close = s.indexOf(')')
            if (close > 1) {
                val inside = s.substring(1, close)
                val rest = s.substring(close + 1).trim()
                if (inside.all { it in '0'..'9' }) {
                    // если после скобок есть уточнение текстом и это не ещё одна ссылка — берём его
                    if (rest.isNotEmpty() && rest[0] != '(') return rest
                    return inside.toIntOrNull()?.let(::name) ?: rest.ifEmpty { s }
                }
            }
        }
        return s
    }
}

/** Разбор ID3v2.2 / 2.3 / 2.4 и ID3v1. */
internal object Id3 {
    private const val HEADER = 10

    /** Размер тега ID3v2 в начале данных вместе с заголовком (и нижним колонтитулом); 0 — тега нет. */
    fun tagLength(reader: ByteReader, at: Long): Long {
        if (reader.size - at < HEADER) return 0
        reader.seek(at)
        if (reader.u8() != 'I'.code || reader.u8() != 'D'.code || reader.u8() != '3'.code) return 0
        val major = reader.u8()
        reader.u8()
        val flags = reader.u8()
        val size = syncSafe(reader)
        if (major == 0xFF || size < 0) return 0
        return HEADER + size + if (major == 4 && flags and 0x10 != 0) HEADER else 0
    }

    private fun syncSafe(reader: ByteReader): Long {
        var value = 0L
        for (i in 0 until 4) {
            val b = reader.u8()
            if (b and 0x80 != 0) return -1
            value = (value shl 7) or b.toLong()
        }
        return value
    }

    /** Читает тег ID3v2, начинающийся с позиции [at]. Возвращает его полную длину (0 — тега нет). */
    fun readV2(reader: ByteReader, at: Long, out: TagBuilder): Long {
        val total = tagLength(reader, at)
        if (total == 0L) return 0
        reader.seek(at + 3)
        val major = reader.u8()
        reader.u8()
        val flags = reader.u8()
        val declared = syncSafe(reader)
        if (major < 2 || major > 4) return total // неизвестная версия: пропускаем целиком
        val available = minOf(declared, reader.remaining())
        if (available < declared) out.damaged = true
        // тег больше предела читается не целиком: текстовые кадры обычно в начале
        val take = minOf(available, out.limits.maxTagBytes.toLong())
        var body = reader.bytes(take, out.limits.maxTagBytes)
        if (flags and 0x80 != 0 && major < 4) body = removeUnsynchronisation(body, body.size)
        try {
            parseFrames(body, major, flags, out)
        } catch (e: TagFormatException) {
            out.damaged = true
        } catch (e: IndexOutOfBoundsException) {
            out.damaged = true
        }
        return total
    }

    /** Обратная операция к unsynchronisation: пара FF 00 превращается в FF. */
    internal fun removeUnsynchronisation(data: ByteArray, length: Int): ByteArray {
        val out = ByteArray(length)
        var n = 0
        var i = 0
        while (i < length) {
            val b = data[i]
            out[n++] = b
            if (b == 0xFF.toByte() && i + 1 < length && data[i + 1] == 0.toByte()) i++
            i++
        }
        return if (n == length) out else out.copyOf(n)
    }

    private fun parseFrames(body: ByteArray, major: Int, tagFlags: Int, out: TagBuilder) {
        var pos = 0
        // расширенный заголовок
        if (tagFlags and 0x40 != 0 && major >= 3) {
            if (body.size < 4) return
            pos = if (major == 3) {
                (4 + Bytes.u32be(body, 0)).coerceAtMost(body.size.toLong()).toInt()
            } else {
                syncSafeAt(body, 0).coerceIn(4, body.size.toLong()).toInt()
            }
        }
        val idLength = if (major == 2) 3 else 4
        val headerLength = if (major == 2) 6 else 10
        var frames = 0
        while (pos + headerLength <= body.size && frames++ < out.limits.maxItems) {
            if (body[pos] == 0.toByte()) break // дальше — заполнитель из нулей
            val id = Bytes.ascii(body, pos, idLength)
            if (!id.all { (it in 'A'..'Z') || (it in '0'..'9') }) break
            var size: Long
            var frameFlags = 0
            if (major == 2) {
                size = Bytes.u24be(body, pos + 3).toLong()
            } else {
                size = if (major == 4) frameSizeV4(body, pos) else Bytes.u32be(body, pos + 4)
                frameFlags = Bytes.u16be(body, pos + 8)
            }
            pos += headerLength
            if (size <= 0) continue
            if (size > body.size - pos) {
                // кадр обрезан: читаем то, что есть, и на этом заканчиваем
                out.damaged = true
                size = (body.size - pos).toLong()
            }
            val end = pos + size.toInt()
            var from = pos
            var skip = false
            var unsync = false
            if (major == 4) {
                if (frameFlags and 0x000C != 0) skip = true // сжатие или шифрование
                if (frameFlags and 0x0040 != 0) from += 1 // группа
                if (frameFlags and 0x0001 != 0) from += 4 // указатель длины данных
                unsync = frameFlags and 0x0002 != 0
            } else if (major == 3) {
                if (frameFlags and 0x00C0 != 0) skip = true
                if (frameFlags and 0x0020 != 0) from += 1
            }
            if (!skip && from < end) {
                var data = body
                var dataFrom = from
                var dataTo = end
                if (unsync) {
                    data = removeUnsynchronisation(body.copyOfRange(from, end), end - from)
                    dataFrom = 0
                    dataTo = data.size
                }
                frame(id, data, dataFrom, dataTo, major, out)
            }
            pos = end
        }
    }

    private fun syncSafeAt(b: ByteArray, i: Int): Long =
        ((Bytes.u8(b, i) and 0x7F).toLong() shl 21) or ((Bytes.u8(b, i + 1) and 0x7F).toLong() shl 14) or
            ((Bytes.u8(b, i + 2) and 0x7F).toLong() shl 7) or (Bytes.u8(b, i + 3) and 0x7F).toLong()

    /**
     * Размер кадра в v2.4 записан по 7 бит на байт. Некоторые программы писали его обычным числом;
     * если «правильное» чтение не попадает на начало следующего кадра, а обычное попадает — берём обычное.
     */
    private fun frameSizeV4(body: ByteArray, pos: Int): Long {
        val safe = syncSafeAt(body, pos + 4)
        val plain = Bytes.u32be(body, pos + 4)
        if (safe == plain) return safe
        val highBits = (0 until 4).any { Bytes.u8(body, pos + 4 + it) and 0x80 != 0 }
        if (highBits) return plain
        fun looksLikeFrame(at: Long): Boolean {
            if (at == body.size.toLong()) return true
            if (at < 0 || at + 10 > body.size) return false
            val i = at.toInt()
            if (body[i] == 0.toByte()) return true
            return (0 until 4).all { val c = Bytes.u8(body, i + it).toChar(); (c in 'A'..'Z') || (c in '0'..'9') }
        }
        val next = pos + 10L
        return if (!looksLikeFrame(next + safe) && looksLikeFrame(next + plain)) plain else safe
    }

    private fun frame(id: String, d: ByteArray, from: Int, to: Int, major: Int, out: TagBuilder) {
        when (id) {
            "TIT2", "TT2" -> out.title(textFrame(d, from, to, out))
            "TPE1", "TP1" -> out.artist(textFrame(d, from, to, out))
            "TALB", "TAL" -> out.album(textFrame(d, from, to, out))
            "TPE2", "TP2" -> out.albumArtist(textFrame(d, from, to, out))
            "TCOM", "TCM" -> out.composer(textFrame(d, from, to, out))
            "TRCK", "TRK" -> out.track(textFrame(d, from, to, out))
            "TPOS", "TPA" -> out.disc(textFrame(d, from, to, out))
            "TYER", "TYE", "TDRC", "TDOR", "TORY" -> out.year(textFrame(d, from, to, out))
            "TCON", "TCO" -> textFrame(d, from, to, out)?.let { out.genre(Id3Genres.resolve(it)) }
            "TLEN", "TLE" -> if (out.durationMillis == null) {
                out.durationMillis = textFrame(d, from, to, out)?.trim()?.toLongOrNull()?.takeIf { it > 0 }
            }
            "TXXX", "TXX" -> userText(d, from, to, out)
            "COMM", "COM" -> comment(d, from, to, out)
            "APIC" -> picture(d, from, to, out, legacy = false)
            "PIC" -> picture(d, from, to, out, legacy = true)
        }
    }

    /** Текстовый кадр: байт кодировки и строка. Из нескольких значений (v2.4) берётся первое. */
    private fun textFrame(d: ByteArray, from: Int, to: Int, out: TagBuilder): String? {
        if (to - from < 2) return null
        val end = minOf(to, from + 1 + out.limits.maxTextBytes)
        val text = decode(d, from + 1, end, Bytes.u8(d, from), out)
        val zero = text.indexOf('\u0000')
        return if (zero >= 0) text.substring(0, zero) else text
    }

    internal fun decode(d: ByteArray, from: Int, to: Int, encoding: Int, out: TagBuilder): String = when (encoding) {
        1 -> TextDecoding.utf16(d, from, to, bigEndianDefault = false)
        2 -> TextDecoding.utf16(d, from, to, bigEndianDefault = true)
        3 -> TextDecoding.utf8(d, from, to)
        else -> TextDecoding.legacy(d, from, to, out.legacyCharset)
    }

    /** Конец строки с нулём на конце; для UTF-16 ноль двухбайтовый и стоит на чётной позиции. */
    private fun terminator(d: ByteArray, from: Int, to: Int, encoding: Int): Int {
        if (encoding == 1 || encoding == 2) {
            var i = from
            while (i + 1 < to) {
                if (d[i] == 0.toByte() && d[i + 1] == 0.toByte()) return i
                i += 2
            }
            return to
        }
        for (i in from until to) if (d[i] == 0.toByte()) return i
        return to
    }

    private fun terminatorLength(encoding: Int) = if (encoding == 1 || encoding == 2) 2 else 1

    private fun userText(d: ByteArray, from: Int, to: Int, out: TagBuilder) {
        if (to - from < 2) return
        val encoding = Bytes.u8(d, from)
        val nameEnd = terminator(d, from + 1, to, encoding)
        val name = TextDecoding.clean(decode(d, from + 1, nameEnd, encoding, out))
        val valueFrom = minOf(to, nameEnd + terminatorLength(encoding))
        val value = decode(d, valueFrom, minOf(to, valueFrom + out.limits.maxTextBytes), encoding, out)
        val first = value.indexOf('\u0000').let { if (it >= 0) value.substring(0, it) else value }
        out.gainField(name, first)
    }

    private fun comment(d: ByteArray, from: Int, to: Int, out: TagBuilder) {
        if (to - from < 5) return
        val encoding = Bytes.u8(d, from)
        val descriptionEnd = terminator(d, from + 4, to, encoding)
        val description = decode(d, from + 4, descriptionEnd, encoding, out)
        // служебные комментарии iTunes (iTunNORM и т.п.) пользователю не нужны
        if (description.startsWith("iTun")) return
        val textFrom = minOf(to, descriptionEnd + terminatorLength(encoding))
        out.comment(decode(d, textFrom, minOf(to, textFrom + out.limits.maxTextBytes), encoding, out).substringBefore('\u0000'))
    }

    private fun picture(d: ByteArray, from: Int, to: Int, out: TagBuilder, legacy: Boolean) {
        if (to - from < 6) return
        val encoding = Bytes.u8(d, from)
        var pos = from + 1
        val mime: String
        if (legacy) {
            mime = Bytes.ascii(d, pos, 3)
            pos += 3
        } else {
            val mimeEnd = terminator(d, pos, to, 0)
            mime = TextDecoding.latin1(d, pos, mimeEnd)
            pos = minOf(to, mimeEnd + 1)
        }
        if (pos >= to) return
        val type = Bytes.u8(d, pos++)
        val descriptionEnd = terminator(d, pos, to, encoding)
        val description = TextDecoding.clean(decode(d, pos, descriptionEnd, encoding, out))
        pos = minOf(to, descriptionEnd + terminatorLength(encoding))
        val size = to - pos
        if (size <= 0) return
        if (size > out.limits.maxPictureBytes || !out.limits.readPictures) {
            out.picture(mime, type, description, null)
        } else {
            out.picture(mime, type, description, d.copyOfRange(pos, to))
        }
    }

    /** ID3v1 / v1.1 — последние 128 байт файла. true — тег есть. */
    fun readV1(reader: ByteReader, out: TagBuilder): Boolean {
        if (reader.size < 128) return false
        reader.seek(reader.size - 128)
        val tag = reader.bytes(128, 128)
        if (!Bytes.startsWith(tag, 0, "TAG")) return false
        fun field(from: Int, length: Int): String {
            var end = from
            while (end < from + length && tag[end] != 0.toByte()) end++
            return TextDecoding.legacy(tag, from, end, out.legacyCharset)
        }
        out.title(field(3, 30))
        out.artist(field(33, 30))
        out.album(field(63, 30))
        out.year(field(93, 4))
        // v1.1: если предпоследний байт комментария нулевой, последний — номер трека
        if (tag[125] == 0.toByte() && tag[126] != 0.toByte()) {
            out.comment(field(97, 28))
            if (out.trackNumber == null) out.trackNumber = Bytes.u8(tag, 126)
        } else {
            out.comment(field(97, 30))
        }
        Id3Genres.name(Bytes.u8(tag, 127))?.let { out.genre(it) }
        return true
    }
}

/** Длительность и параметры MP3 по заголовкам кадров MPEG (ISO/IEC 11172-3, 13818-3). */
internal object Mp3 {
    private val bitratesV1L1 = intArrayOf(0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448)
    private val bitratesV1L2 = intArrayOf(0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384)
    private val bitratesV1L3 = intArrayOf(0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320)
    private val bitratesV2L1 = intArrayOf(0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256)
    private val bitratesV2L23 = intArrayOf(0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160)
    private val rates = intArrayOf(44100, 48000, 32000)

    class Frame(val version: Int, val layer: Int, val bitrateKbps: Int, val sampleRate: Int, val channels: Int, val length: Int, val samples: Int)

    /** Разбирает четыре байта заголовка кадра; null — это не заголовок. */
    fun header(h: Long): Frame? {
        if (h and 0xFFE00000L != 0xFFE00000L) return null
        val versionBits = ((h shr 19) and 3).toInt()
        val layerBits = ((h shr 17) and 3).toInt()
        val bitrateIndex = ((h shr 12) and 15).toInt()
        val rateIndex = ((h shr 10) and 3).toInt()
        val padding = ((h shr 9) and 1).toInt()
        val mode = ((h shr 6) and 3).toInt()
        if (versionBits == 1 || layerBits == 0 || bitrateIndex == 0 || bitrateIndex == 15 || rateIndex == 3) return null
        val version = when (versionBits) {
            3 -> 1
            2 -> 2
            else -> 25 // MPEG 2.5
        }
        val layer = 4 - layerBits
        val bitrate = when {
            version == 1 && layer == 1 -> bitratesV1L1
            version == 1 && layer == 2 -> bitratesV1L2
            version == 1 -> bitratesV1L3
            layer == 1 -> bitratesV2L1
            else -> bitratesV2L23
        }[bitrateIndex]
        val sampleRate = rates[rateIndex] / when (version) {
            1 -> 1
            2 -> 2
            else -> 4
        }
        val samples = when {
            layer == 1 -> 384
            layer == 2 -> 1152
            version == 1 -> 1152
            else -> 576
        }
        val length = if (layer == 1) (12 * bitrate * 1000 / sampleRate + padding) * 4 else samples / 8 * bitrate * 1000 / sampleRate + padding
        if (length < 24) return null
        return Frame(version, layer, bitrate, sampleRate, if (mode == 3) 1 else 2, length, samples)
    }

    /**
     * Ищет первый кадр начиная с [start] и заполняет длительность, частоту, каналы, битрейт.
     * @param audioEnd где кончается звук (без ID3v1 в хвосте)
     * @return true — это действительно MPEG-звук
     */
    fun probe(reader: ByteReader, start: Long, audioEnd: Long, out: TagBuilder): Boolean {
        val window = minOf(128L * 1024, reader.size - start)
        if (window < 8) return false
        reader.seek(start)
        val data = reader.bytes(window, 128 * 1024)
        var i = 0
        while (i + 4 <= data.size) {
            if (data[i] != 0xFF.toByte()) {
                i++
                continue
            }
            val frame = header(Bytes.u32be(data, i))
            if (frame == null) {
                i++
                continue
            }
            // настоящий кадр подтверждается следующим заголовком ровно через длину кадра
            val next = i + frame.length
            val confirmed = if (next + 4 <= data.size) {
                header(Bytes.u32be(data, next))?.let { it.sampleRate == frame.sampleRate && it.layer == frame.layer } == true
            } else {
                start + next >= reader.size - 4 // кадр последний в файле
            }
            if (!confirmed) {
                i++
                continue
            }
            out.sampleRate = frame.sampleRate
            out.channels = frame.channels
            val frameCount = vbrFrames(data, i, frame)
            val audioBytes = (audioEnd - (start + i)).coerceAtLeast(0)
            if (frameCount != null && frameCount > 0) {
                val millis = frameCount * frame.samples * 1000L / frame.sampleRate
                if (out.durationMillis == null) out.durationMillis = millis
                if (millis > 0) out.bitrateKbps = (audioBytes * 8 / millis).toInt()
            } else {
                out.bitrateKbps = frame.bitrateKbps
                if (out.durationMillis == null) out.durationMillis = audioBytes * 8 / frame.bitrateKbps
            }
            return true
        }
        return false
    }

    /** Число кадров из заголовка Xing/Info или VBRI в первом кадре; null — заголовка нет. */
    private fun vbrFrames(data: ByteArray, at: Int, frame: Frame): Long? {
        if (frame.layer != 3) return null
        val sideInfo = if (frame.version == 1) (if (frame.channels == 1) 17 else 32) else (if (frame.channels == 1) 9 else 17)
        val xing = at + 4 + sideInfo
        if (xing + 12 <= data.size && (Bytes.startsWith(data, xing, "Xing") || Bytes.startsWith(data, xing, "Info"))) {
            val flags = Bytes.u32be(data, xing + 4)
            if (flags and 1L != 0L) return Bytes.u32be(data, xing + 8)
        }
        val vbri = at + 4 + 32
        if (vbri + 18 <= data.size && Bytes.startsWith(data, vbri, "VBRI")) return Bytes.u32be(data, vbri + 14)
        return null
    }
}
