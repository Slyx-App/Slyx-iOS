// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Комментарии Vorbis — общий формат тегов FLAC, Ogg Vorbis и Opus: пары «КЛЮЧ=значение» в UTF-8. */
internal object VorbisComment {
    /** Разбирает блок комментариев из [d] начиная с [from]. */
    fun parse(d: ByteArray, from: Int, to: Int, out: TagBuilder) {
        var pos = from
        if (pos + 4 > to) return
        val vendorLength = Bytes.u32le(d, pos)
        pos += 4
        if (vendorLength > to - pos) {
            out.damaged = true
            return
        }
        pos += vendorLength.toInt()
        if (pos + 4 > to) return
        val count = Bytes.u32le(d, pos)
        pos += 4
        var index = 0L
        while (index++ < count && index <= out.limits.maxItems && pos + 4 <= to) {
            val length = Bytes.u32le(d, pos)
            pos += 4
            if (length > to - pos) {
                out.damaged = true
                return
            }
            val end = pos + length.toInt()
            var eq = pos
            while (eq < end && d[eq] != '='.code.toByte()) eq++
            if (eq < end) field(Bytes.ascii(d, pos, eq - pos).uppercase(), d, eq + 1, end, out)
            pos = end
        }
    }

    private fun field(key: String, d: ByteArray, from: Int, to: Int, out: TagBuilder) {
        if (key == "METADATA_BLOCK_PICTURE") {
            out.hasPicture = true
            if (!out.limits.readPictures || to - from > out.limits.maxPictureBytes.toLong() * 4 / 3 + 1024) return
            val block = TextDecoding.base64(Bytes.ascii(d, from, to - from), out.limits.maxPictureBytes + 1024) ?: return
            try {
                Flac.picture(block, 0, block.size, out)
            } catch (e: IndexOutOfBoundsException) {
                out.damaged = true
            }
            return
        }
        if (key == "COVERART") {
            out.hasPicture = true
            return
        }
        val value = TextDecoding.utf8(d, from, minOf(to, from + out.limits.maxTextBytes))
        when (key) {
            "TITLE" -> out.title(value)
            "ARTIST" -> out.artist(value)
            "ALBUM" -> out.album(value)
            "ALBUMARTIST", "ALBUM ARTIST", "ALBUM_ARTIST" -> out.albumArtist(value)
            "GENRE" -> out.genre(value)
            "DATE", "YEAR", "ORIGINALDATE" -> out.year(value)
            "TRACKNUMBER", "TRACK" -> out.track(value)
            "TRACKTOTAL", "TOTALTRACKS" -> if (out.trackTotal == null) out.trackTotal = value.trim().toIntOrNull()
            "DISCNUMBER", "DISC" -> out.disc(value)
            "DISCTOTAL", "TOTALDISCS" -> if (out.discTotal == null) out.discTotal = value.trim().toIntOrNull()
            "COMPOSER" -> out.composer(value)
            "COMMENT", "DESCRIPTION" -> out.comment(value)
            else -> out.gainField(key, value)
        }
    }
}

/** FLAC: блоки метаданных STREAMINFO, VORBIS_COMMENT, PICTURE. */
internal object Flac {
    /** [at] — позиция метки «fLaC». */
    fun read(reader: ByteReader, at: Long, out: TagBuilder) {
        reader.seek(at + 4)
        var blocks = 0
        while (blocks++ < out.limits.maxItems && reader.remaining() >= 4) {
            val header = reader.u8()
            val length = reader.u24be().toLong()
            val last = header and 0x80 != 0
            val type = header and 0x7F
            val next = reader.position + length
            if (next > reader.size) {
                out.damaged = true
                if (type != 0) return
            }
            when (type) {
                0 -> if (length >= 18 && reader.remaining() >= 18) {
                    val d = reader.bytes(18, 18)
                    // 16+16 бит размеры блока, 24+24 размеры кадра, затем 20 бит частота, 3 канала, 5 разрядность, 36 число отсчётов
                    val sampleRate = (Bytes.u8(d, 10) shl 12) or (Bytes.u8(d, 11) shl 4) or (Bytes.u8(d, 12) shr 4)
                    val channels = ((Bytes.u8(d, 12) shr 1) and 7) + 1
                    val totalSamples = ((Bytes.u8(d, 13) and 0x0F).toLong() shl 32) or Bytes.u32be(d, 14)
                    out.sampleRate = sampleRate
                    out.channels = channels
                    if (sampleRate > 0 && totalSamples > 0) out.durationMillis = totalSamples * 1000 / sampleRate
                }
                4 -> if (length <= out.limits.maxTagBytes && next <= reader.size) {
                    val d = reader.bytes(length, out.limits.maxTagBytes)
                    VorbisComment.parse(d, 0, d.size, out)
                }
                6 -> {
                    out.hasPicture = true
                    if (out.limits.readPictures && length <= out.limits.maxPictureBytes + 1024L && next <= reader.size) {
                        val d = reader.bytes(length, out.limits.maxPictureBytes + 1024)
                        try {
                            picture(d, 0, d.size, out)
                        } catch (e: IndexOutOfBoundsException) {
                            out.damaged = true
                        }
                    }
                }
            }
            if (last || next > reader.size) break
            reader.seek(next)
        }
        val millis = out.durationMillis
        if (millis != null && millis > 0) out.bitrateKbps = ((reader.size - at) * 8 / millis).toInt()
    }

    /** Блок PICTURE: вид, MIME, описание, размеры, данные. */
    fun picture(d: ByteArray, from: Int, to: Int, out: TagBuilder) {
        var pos = from
        if (pos + 8 > to) return
        val type = Bytes.u32be(d, pos).toInt()
        val mimeLength = Bytes.u32be(d, pos + 4)
        pos += 8
        if (mimeLength > to - pos) return
        val mime = Bytes.ascii(d, pos, mimeLength.toInt())
        pos += mimeLength.toInt()
        if (pos + 4 > to) return
        val descriptionLength = Bytes.u32be(d, pos)
        pos += 4
        if (descriptionLength > to - pos) return
        val description = TextDecoding.utf8(d, pos, pos + descriptionLength.toInt())
        pos += descriptionLength.toInt() + 16 // ширина, высота, глубина цвета, число цветов
        if (pos + 4 > to) return
        val dataLength = Bytes.u32be(d, pos)
        pos += 4
        if (dataLength > to - pos || dataLength > out.limits.maxPictureBytes) {
            out.picture(mime, type, description, null)
            return
        }
        out.picture(mime, type, description, d.copyOfRange(pos, pos + dataLength.toInt()))
    }
}

/** Ogg: Vorbis и Opus — заголовок, комментарии, длительность по последней странице. */
internal object Ogg {
    /** Возвращает распознанный формат или null, если внутри Ogg что-то другое. */
    fun read(reader: ByteReader, out: TagBuilder): MediaFormat? {
        reader.seek(0)
        var serial = -1L
        var packet = ByteArray(0)
        var packetLength = 0
        var tooBig = false
        var packetIndex = 0
        var format: MediaFormat? = null
        var preSkip = 0
        var pages = 0
        var done = false
        while (!done && pages++ < out.limits.maxItems && reader.remaining() >= 27) {
            val pageStart = reader.position
            if (reader.ascii(4) != "OggS") {
                out.damaged = true
                break
            }
            reader.skip(2) // версия и вид страницы
            reader.skip(8) // позиция (granule)
            val pageSerial = reader.u32le()
            reader.skip(8) // номер страницы и контрольная сумма
            val segments = reader.u8()
            if (reader.remaining() < segments) {
                out.damaged = true
                break
            }
            val table = reader.bytes(segments.toLong(), 255)
            var bodyLength = 0
            for (s in table) bodyLength += s.toInt() and 0xFF
            if (serial == -1L) serial = pageSerial
            if (pageSerial != serial) {
                // страница другого потока (например, видео): пропускаем
                if (reader.remaining() < bodyLength) break
                reader.skip(bodyLength.toLong())
                continue
            }
            if (reader.remaining() < bodyLength) out.damaged = true
            for (s in table) {
                val segment = s.toInt() and 0xFF
                val available = minOf(segment.toLong(), reader.remaining()).toInt()
                if (!tooBig && packetLength + available <= out.limits.maxTagBytes) {
                    if (packetLength + available > packet.size) packet = packet.copyOf(maxOf(packet.size * 2, packetLength + available, 4096))
                    if (available > 0) {
                        val chunk = reader.bytes(available.toLong(), 255)
                        chunk.copyInto(packet, packetLength)
                    }
                    packetLength += available
                } else {
                    tooBig = true
                    reader.skip(available.toLong())
                }
                if (available < segment) {
                    done = true
                    break
                }
                if (segment < 255) {
                    // пакет закончен
                    if (packetIndex == 0) {
                        format = identify(packet, packetLength, out)
                        if (format == null) return null
                        if (format == MediaFormat.OGG_OPUS && packetLength >= 12) preSkip = Bytes.u16le(packet, 10)
                    } else if (packetIndex == 1) {
                        if (!tooBig) comments(packet, packetLength, format, out) else out.hasPicture = true
                        done = true
                        break
                    }
                    packetIndex++
                    packetLength = 0
                    tooBig = false
                }
            }
            if (reader.position <= pageStart) break
        }
        if (format == null) return null
        duration(reader, serial, format, preSkip, out)
        return format
    }

    private fun identify(p: ByteArray, length: Int, out: TagBuilder): MediaFormat? {
        if (length >= 30 && Bytes.u8(p, 0) == 1 && Bytes.startsWith(p, 1, "vorbis")) {
            out.channels = Bytes.u8(p, 11)
            out.sampleRate = Bytes.u32le(p, 12).toInt()
            val nominal = Bytes.u32le(p, 20)
            if (nominal in 1..10_000_000) out.bitrateKbps = (nominal / 1000).toInt()
            return MediaFormat.OGG_VORBIS
        }
        if (length >= 19 && Bytes.startsWith(p, 0, "OpusHead")) {
            out.channels = Bytes.u8(p, 9)
            out.sampleRate = 48000 // Opus всегда декодируется в 48 кГц
            return MediaFormat.OGG_OPUS
        }
        return null
    }

    private fun comments(p: ByteArray, length: Int, format: MediaFormat?, out: TagBuilder) {
        try {
            if (format == MediaFormat.OGG_VORBIS && length > 7 && Bytes.u8(p, 0) == 3 && Bytes.startsWith(p, 1, "vorbis")) {
                VorbisComment.parse(p, 7, length, out)
            } else if (format == MediaFormat.OGG_OPUS && length > 8 && Bytes.startsWith(p, 0, "OpusTags")) {
                VorbisComment.parse(p, 8, length, out)
            }
        } catch (e: IndexOutOfBoundsException) {
            out.damaged = true
        }
    }

    /** Длительность — по позиции (granule) последней страницы нашего потока. */
    private fun duration(reader: ByteReader, serial: Long, format: MediaFormat, preSkip: Int, out: TagBuilder) {
        val rate = out.sampleRate ?: return
        if (rate <= 0) return
        var window = 64L * 1024
        // последняя страница обычно в самом хвосте; если там мусор, смотрим кусок побольше
        for (attempt in 0 until 3) {
            val length = minOf(window, reader.size)
            reader.seek(reader.size - length)
            val tail = reader.bytes(length, 1024 * 1024)
            var i = tail.size - 27
            while (i >= 0) {
                if (Bytes.startsWith(tail, i, "OggS") && tail[i + 4] == 0.toByte() && Bytes.u32le(tail, i + 14) == serial) {
                    val granule = Bytes.u32le(tail, i + 6) or (Bytes.u32le(tail, i + 10) shl 32)
                    if (granule > 0) {
                        val samples = if (format == MediaFormat.OGG_OPUS) granule - preSkip else granule
                        if (samples > 0) {
                            out.durationMillis = samples * 1000 / rate
                            if (out.bitrateKbps == null) out.bitrateKbps = (reader.size * 8 / out.durationMillis!!.coerceAtLeast(1)).toInt()
                        }
                        return
                    }
                }
                i--
            }
            if (length == reader.size) return
            window *= 4
        }
    }
}
