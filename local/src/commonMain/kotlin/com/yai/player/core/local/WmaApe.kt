// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Разбор WMA/ASF (Advanced Systems Format) — свойства файла и дескрипторы тегов. */
internal object Wma {
    // 16-байтный GUID заголовка ASF: 75B22630-668E-11CF-A6D9-00AA0062CE6C
    private val ASF_HEADER_GUID = byteArrayOf(
        0x30.toByte(), 0x26.toByte(), 0xB2.toByte(), 0x75.toByte(),
        0x8E.toByte(), 0x66.toByte(), 0xCF.toByte(), 0x11.toByte(),
        0xA6.toByte(), 0xD9.toByte(), 0x00.toByte(), 0xAA.toByte(),
        0x00.toByte(), 0x62.toByte(), 0xCE.toByte(), 0x6C.toByte(),
    )

    // GUID объекта свойств файла (File Properties Object): 8CABDCA1-A947-11CF-8EE4-00C00C205365
    private val FILE_PROPS_GUID = byteArrayOf(
        0xA1.toByte(), 0xDC.toByte(), 0xAB.toByte(), 0x8C.toByte(),
        0x47.toByte(), 0xA9.toByte(), 0xCF.toByte(), 0x11.toByte(),
        0x8E.toByte(), 0xE4.toByte(), 0x00.toByte(), 0xC0.toByte(),
        0x0C.toByte(), 0x20.toByte(), 0x53.toByte(), 0x65.toByte(),
    )

    // GUID описания содержимого (Content Description Object): 75B22633-668E-11CF-A6D9-00AA0062CE6C
    private val CONTENT_DESC_GUID = byteArrayOf(
        0x33.toByte(), 0x26.toByte(), 0xB2.toByte(), 0x75.toByte(),
        0x8E.toByte(), 0x66.toByte(), 0xCF.toByte(), 0x11.toByte(),
        0xA6.toByte(), 0xD9.toByte(), 0x00.toByte(), 0xAA.toByte(),
        0x00.toByte(), 0x62.toByte(), 0xCE.toByte(), 0x6C.toByte(),
    )

    // GUID расширенного описания (Extended Content Description): D2D0A440-E307-11D2-97F0-00A0C95EA850
    private val EXT_CONTENT_DESC_GUID = byteArrayOf(
        0x40.toByte(), 0xA4.toByte(), 0xD0.toByte(), 0xD2.toByte(),
        0x07.toByte(), 0xE3.toByte(), 0xD2.toByte(), 0x11.toByte(),
        0x97.toByte(), 0xF0.toByte(), 0x00.toByte(), 0xA0.toByte(),
        0xC9.toByte(), 0x5E.toByte(), 0xA8.toByte(), 0x50.toByte(),
    )

    fun matches(head: ByteArray): Boolean {
        if (head.size < 16) return false
        for (i in 0 until 16) {
            if (head[i] != ASF_HEADER_GUID[i]) return false
        }
        return true
    }

    fun read(reader: ByteReader, out: TagBuilder) {
        if (reader.size < 30) return
        reader.seek(16) // переходим после GUID заголовка
        val headerSize = reader.u64le()
        val numSubObjects = reader.u32le()
        reader.skip(2) // 2 зарезервированных байта

        var pos = 30L
        val maxPos = minOf(reader.size, headerSize)
        var objectsRead = 0

        while (pos + 24 <= maxPos && objectsRead++ < out.limits.maxItems) {
            reader.seek(pos)
            val guid = reader.bytes(16, 16)
            val objSize = reader.u64le()
            if (objSize < 24) break
            val dataPos = pos + 24
            val nextPos = pos + objSize

            when {
                matchesGuid(guid, FILE_PROPS_GUID) -> {
                    // File Properties Object
                    // смещение playDuration внутри объекта: 40 байт от начала данных (dataPos + 40)
                    if (dataPos + 48 <= reader.size) {
                        reader.seek(dataPos + 40)
                        val playDuration100Ns = reader.u64le()
                        val prerollMs = reader.u64le()
                        val durationMs = (playDuration100Ns / 10_000L) - prerollMs
                        if (durationMs > 0) out.durationMillis = durationMs
                    }
                }
                matchesGuid(guid, CONTENT_DESC_GUID) -> {
                    // Content Description Object
                    if (dataPos + 10 <= reader.size) {
                        reader.seek(dataPos)
                        val titleLen = reader.u16le()
                        val authorLen = reader.u16le()
                        val copyrightLen = reader.u16le()
                        val descLen = reader.u16le()
                        val ratingLen = reader.u16le()

                        if (titleLen > 0) out.title(readUtf16Le(reader, titleLen))
                        if (authorLen > 0) out.artist(readUtf16Le(reader, authorLen))
                        if (copyrightLen > 0) reader.skip(copyrightLen.toLong())
                        if (descLen > 0) out.comment(readUtf16Le(reader, descLen))
                    }
                }
                matchesGuid(guid, EXT_CONTENT_DESC_GUID) -> {
                    // Extended Content Description Object
                    if (dataPos + 2 <= reader.size) {
                        reader.seek(dataPos)
                        val count = reader.u16le()
                        var d = 0
                        while (d++ < count && reader.position + 4 < nextPos && reader.position < reader.size) {
                            val nameLen = reader.u16le()
                            val name = readUtf16Le(reader, nameLen)?.trimEnd('\u0000')
                            val valType = reader.u16le()
                            val valLen = reader.u16le()
                            val valueStr = when (valType) {
                                0 -> readUtf16Le(reader, valLen)?.trimEnd('\u0000') // String
                                1 -> { reader.skip(valLen.toLong()); null } // Byte array
                                2 -> { // Bool (4 bytes)
                                    val b = reader.u32le()
                                    b.toString()
                                }
                                3 -> { // DWORD (4 bytes)
                                    val num = reader.u32le()
                                    num.toString()
                                }
                                4 -> { // QWORD (8 bytes)
                                    val num = reader.u64le()
                                    num.toString()
                                }
                                5 -> { // WORD (2 bytes)
                                    val num = reader.u16le()
                                    num.toString()
                                }
                                else -> { reader.skip(valLen.toLong()); null }
                            }

                            if (name != null && valueStr != null) {
                                when (name.uppercase()) {
                                    "WM/ALBUMTITLE" -> out.album(valueStr)
                                    "WM/GENRE" -> out.genre(valueStr)
                                    "WM/YEAR" -> out.year(valueStr)
                                    "WM/TRACKNUMBER" -> out.track(valueStr)
                                    "WM/COMPOSER" -> out.composer(valueStr)
                                    "WM/ALBUMARTIST" -> out.albumArtist(valueStr)
                                }
                            }
                        }
                    }
                }
            }

            if (nextPos <= pos) break
            pos = nextPos
        }
    }

    private fun matchesGuid(b1: ByteArray, b2: ByteArray): Boolean {
        if (b1.size != 16 || b2.size != 16) return false
        for (i in 0 until 16) if (b1[i] != b2[i]) return false
        return true
    }

    private fun readUtf16Le(reader: ByteReader, bytesCount: Int): String? {
        if (bytesCount <= 0 || reader.remaining() < bytesCount) return null
        val chars = CharArray(bytesCount / 2)
        for (i in chars.indices) {
            val c = reader.u16le()
            chars[i] = c.toChar()
        }
        if (bytesCount % 2 != 0) reader.skip(1)
        return chars.concatToString()
    }
}

/** Разбор APE (Monkey's Audio) и тегов APEv2. */
internal object Ape {
    fun matches(head: ByteArray): Boolean {
        return Bytes.startsWith(head, 0, "MAC ")
    }

    fun read(reader: ByteReader, start: Long, out: TagBuilder) {
        reader.seek(start)
        if (reader.size - start < 32) return

        val magic = reader.ascii(4)
        if (magic != "MAC ") return

        val version = reader.u16le()
        if (version >= 3980) {
            // Современный заголовок APE v3.98+
            reader.skip(2) // compression_level
            reader.skip(2) // format_flags
            val blocksPerFrame = reader.u32le()
            val finalFrameBlocks = reader.u32le()
            val totalFrames = reader.u32le()
            val bitsPerSample = reader.u16le()
            val channels = reader.u16le()
            val sampleRate = reader.u32le().toInt()

            if (sampleRate > 0 && totalFrames > 0) {
                out.sampleRate = sampleRate
                out.channels = channels
                val totalSamples = (totalFrames - 1L) * blocksPerFrame + finalFrameBlocks
                out.durationMillis = (totalSamples * 1000L) / sampleRate
            }
        }

        // Поиск тегов APEv2: в конце файла (перед возможным ID3v1) или в начале
        readApeTag(reader, out)
    }

    private fun readApeTag(reader: ByteReader, out: TagBuilder) {
        // Проверяем наличие APEv2 футера/хедера в конце файла (последние 32..160 байт)
        val hasId3v1 = reader.size >= 128
        val checkOffsets = listOf(
            reader.size - 32, // без ID3v1
            reader.size - 128 - 32, // с ID3v1
            0L, // в начале файла
        )

        for (offset in checkOffsets) {
            if (offset < 0 || offset + 32 > reader.size) continue
            reader.seek(offset)
            val tagMagic = reader.bytesAvailable(8)
            if (Bytes.startsWith(tagMagic, 0, "APETAGEX")) {
                val version = reader.u32le()
                val tagSize = reader.u32le()
                val itemCount = reader.u32le().toInt()
                val flags = reader.u32le()

                // Определяем начало тегов
                val tagStart = if (offset == 0L) 32L else (offset + 32 - tagSize)
                if (tagStart in 0L..reader.size) {
                    parseApeItems(reader, tagStart, minOf(itemCount, out.limits.maxItems), out)
                    return
                }
            }
        }
    }

    private fun parseApeItems(reader: ByteReader, start: Long, count: Int, out: TagBuilder) {
        reader.seek(start)
        var itemsParsed = 0

        while (itemsParsed++ < count && reader.position + 8 < reader.size) {
            val valLen = reader.u32le().toInt()
            val flags = reader.u32le()

            // Читаем ключ до нулевого байта 0x00
            val keyChars = StringBuilder()
            while (reader.position < reader.size) {
                val b = reader.u8()
                if (b == 0) break
                keyChars.append(b.toChar())
                if (keyChars.length > 256) break
            }
            val key = keyChars.toString()
            if (valLen in 0..out.limits.maxTextBytes && reader.remaining() >= valLen) {
                val valBytes = reader.bytes(valLen.toLong(), out.limits.maxTextBytes)
                val isUtf8 = (flags and 0x06) == 0L // item contains utf-8 text
                if (isUtf8) {
                    val value = TextDecoding.clean(valBytes.decodeToString())
                    when (key.uppercase()) {
                        "TITLE" -> out.title(value)
                        "ARTIST" -> out.artist(value)
                        "ALBUM" -> out.album(value)
                        "ALBUM ARTIST", "ALBUMARTIST" -> out.albumArtist(value)
                        "GENRE" -> out.genre(value)
                        "YEAR" -> out.year(value)
                        "TRACK" -> out.track(value)
                        "COMPOSER" -> out.composer(value)
                        "COMMENT" -> out.comment(value)
                        else -> out.gainField(key, value)
                    }
                }
            } else {
                break
            }
        }
    }
}
