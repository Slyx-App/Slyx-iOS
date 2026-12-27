// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** MP4 / M4A / MOV: дерево атомов. Нужны moov/mvhd (длительность), дорожки (звук или видео) и moov/udta/meta/ilst (теги). */
internal object Mp4 {
    private class State(val out: TagBuilder) {
        var atoms = 0
        var hasVideo = false
        var hasAudio = false
    }

    /** @return вид содержимого: видео, если есть видеодорожка */
    fun read(reader: ByteReader, out: TagBuilder): MediaKind {
        val state = State(out)
        walk(reader, 0, reader.size, 0, "", state)
        val millis = out.durationMillis
        if (millis != null && millis > 0 && out.bitrateKbps == null) out.bitrateKbps = (reader.size * 8 / millis).toInt()
        return if (state.hasVideo) MediaKind.VIDEO else MediaKind.AUDIO
    }

    private fun walk(reader: ByteReader, start: Long, end: Long, depth: Int, path: String, state: State) {
        if (depth > 12) return
        var pos = start
        while (pos + 8 <= end && state.atoms++ < state.out.limits.maxItems) {
            reader.seek(pos)
            var size = reader.u32be()
            val type = reader.ascii(4)
            var header = 8L
            if (size == 1L) {
                if (pos + 16 > end) break
                size = reader.u64be()
                header = 16
            } else if (size == 0L) {
                size = end - pos // атом до конца файла
            }
            if (size < header) {
                state.out.damaged = true
                break
            }
            var atomEnd = pos + size
            if (atomEnd > end || atomEnd < pos) {
                // атом выходит за границы: файл обрезан — читаем, что есть
                state.out.damaged = true
                atomEnd = end
            }
            val body = pos + header
            atom(reader, type, body, atomEnd, depth, path, state)
            pos = atomEnd
        }
    }

    private fun atom(reader: ByteReader, type: String, body: Long, end: Long, depth: Int, path: String, state: State) {
        val out = state.out
        when {
            type == "moov" && depth == 0 -> walk(reader, body, end, depth + 1, "moov", state)
            path == "moov" && type == "mvhd" -> duration(reader, body, end, out)
            path == "moov" && type == "trak" -> walk(reader, body, end, depth + 1, "trak", state)
            path == "trak" && type == "mdia" -> walk(reader, body, end, depth + 1, "mdia", state)
            path == "mdia" && type == "hdlr" && end - body >= 12 -> {
                reader.seek(body + 8)
                when (reader.ascii(4)) {
                    "vide" -> state.hasVideo = true
                    "soun" -> state.hasAudio = true
                }
            }
            path == "mdia" && type == "minf" -> walk(reader, body, end, depth + 1, "minf", state)
            path == "minf" && type == "stbl" -> walk(reader, body, end, depth + 1, "stbl", state)
            path == "stbl" && type == "stsd" && end - body >= 44 -> {
                // первая запись: 4 размер, 4 формат, 6 запас, 2 ссылка, 8 версия/изготовитель, 2 каналы, 2 разрядность, 4, 4 частота (16.16)
                reader.seek(body + 8 + 4)
                val format = reader.ascii(4)
                if (format == "mp4a" || format == "alac" || format == "Opus" || format == "fLaC" || format == "ac-3" || format == "ec-3") {
                    reader.seek(body + 8 + 8 + 8 + 8)
                    val channels = reader.u16be()
                    reader.skip(6)
                    val rate = reader.u32be() shr 16
                    if (out.channels == null && channels in 1..64) out.channels = channels
                    if (out.sampleRate == null && rate > 0) out.sampleRate = rate.toInt()
                }
            }
            (path == "moov" || path == "trak") && type == "udta" -> walk(reader, body, end, depth + 1, "udta", state)
            (path == "udta" || path == "moov" || path == "") && type == "meta" -> {
                // обычно после заголовка идут 4 байта версии; в старых файлах QuickTime их нет
                var inner = body
                if (end - body >= 12) {
                    reader.seek(body + 4)
                    val maybeType = reader.ascii(4)
                    // если сразу после заголовка стоит атом hdlr, версии нет
                    if (maybeType != "hdlr") inner = body + 4
                }
                walk(reader, inner, end, depth + 1, "meta", state)
            }
            path == "meta" && type == "ilst" -> items(reader, body, end, state)
        }
    }

    private fun duration(reader: ByteReader, body: Long, end: Long, out: TagBuilder) {
        if (end - body < 20) return
        reader.seek(body)
        val version = reader.u8()
        reader.skip(3)
        val timescale: Long
        val duration: Long
        if (version == 1) {
            if (end - body < 32) return
            reader.skip(16)
            timescale = reader.u32be()
            duration = reader.u64be()
        } else {
            reader.skip(8)
            timescale = reader.u32be()
            duration = reader.u32be()
        }
        // 0xFFFFFFFF означает «длительность неизвестна»
        if (timescale > 0 && duration > 0 && duration != 0xFFFFFFFFL && duration < Long.MAX_VALUE / 1000) {
            out.durationMillis = duration * 1000 / timescale
        }
    }

    /** Список тегов ilst: каждый элемент содержит атом data с типом значения и самим значением. */
    private fun items(reader: ByteReader, start: Long, end: Long, state: State) {
        val out = state.out
        var pos = start
        while (pos + 8 <= end && state.atoms++ < out.limits.maxItems) {
            reader.seek(pos)
            val size = reader.u32be()
            val name = reader.ascii(4)
            if (size < 8 || pos + size > end) {
                out.damaged = true
                break
            }
            item(reader, name, pos + 8, pos + size, out)
            pos += size
        }
    }

    private fun item(reader: ByteReader, name: String, start: Long, end: Long, out: TagBuilder) {
        var pos = start
        var mean: String? = null
        var freeformName: String? = null
        var guard = 0
        while (pos + 8 <= end && guard++ < 64) {
            reader.seek(pos)
            val size = reader.u32be()
            val type = reader.ascii(4)
            if (size < 8 || pos + size > end) {
                out.damaged = true
                return
            }
            val bodyLength = size - 8
            when (type) {
                "mean" -> if (bodyLength in 4..1024) {
                    reader.skip(4)
                    mean = TextDecoding.utf8(reader.bytes(bodyLength - 4, 1024))
                }
                "name" -> if (bodyLength in 4..1024) {
                    reader.skip(4)
                    freeformName = TextDecoding.utf8(reader.bytes(bodyLength - 4, 1024))
                }
                "data" -> if (bodyLength >= 8) {
                    val kind = (reader.u32be() and 0xFFFFFF).toInt()
                    reader.skip(4)
                    value(reader, name, freeformName, kind, bodyLength - 8, out)
                }
            }
            pos += size
        }
    }

    private fun value(reader: ByteReader, name: String, freeformName: String?, kind: Int, length: Long, out: TagBuilder) {
        if (name == "covr") {
            if (length > out.limits.maxPictureBytes || !out.limits.readPictures) {
                out.picture("", 3, "", null)
            } else {
                val mime = when (kind) {
                    13 -> "image/jpeg"
                    14 -> "image/png"
                    else -> ""
                }
                out.picture(mime, 3, "", reader.bytes(length, out.limits.maxPictureBytes))
            }
            return
        }
        if (length > out.limits.maxTextBytes) return
        val data = reader.bytes(length, out.limits.maxTextBytes)
        fun text(): String = if (kind == 2) TextDecoding.utf16(data, bigEndianDefault = true) else TextDecoding.utf8(data)
        when (name) {
            "©nam" -> out.title(text())
            "©ART" -> out.artist(text())
            "©alb" -> out.album(text())
            "aART" -> out.albumArtist(text())
            "©day" -> out.year(text())
            "©gen" -> out.genre(text())
            "©wrt" -> out.composer(text())
            "©cmt" -> out.comment(text())
            "gnre" -> if (data.size >= 2) Id3Genres.name(Bytes.u16be(data, 0) - 1)?.let { out.genre(it) }
            "trkn" -> if (data.size >= 6) {
                if (out.trackNumber == null) out.trackNumber = Bytes.u16be(data, 2).takeIf { it > 0 }
                if (out.trackTotal == null) out.trackTotal = Bytes.u16be(data, 4).takeIf { it > 0 }
            }
            "disk" -> if (data.size >= 6) {
                if (out.discNumber == null) out.discNumber = Bytes.u16be(data, 2).takeIf { it > 0 }
                if (out.discTotal == null) out.discTotal = Bytes.u16be(data, 4).takeIf { it > 0 }
            }
            "----" -> if (freeformName != null) out.gainField(freeformName, text())
        }
    }
}
