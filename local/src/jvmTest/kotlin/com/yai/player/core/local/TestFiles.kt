// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

import java.io.ByteArrayOutputStream
import java.nio.charset.Charset

/** Сборка маленьких медиафайлов прямо в тестах: в репозитории нет ни одного двоичного файла. */
class Bin {
    private val out = ByteArrayOutputStream()

    fun bytes(vararg b: Int) = apply { for (x in b) out.write(x) }
    fun raw(b: ByteArray) = apply { out.write(b) }
    fun ascii(s: String) = apply { out.write(s.toByteArray(Charsets.ISO_8859_1)) }
    fun text(s: String, charset: Charset = Charsets.UTF_8) = apply { out.write(s.toByteArray(charset)) }
    fun u16be(v: Int) = bytes(v shr 8 and 0xFF, v and 0xFF)
    fun u24be(v: Int) = bytes(v shr 16 and 0xFF, v shr 8 and 0xFF, v and 0xFF)
    fun u32be(v: Long) = bytes((v shr 24 and 0xFF).toInt(), (v shr 16 and 0xFF).toInt(), (v shr 8 and 0xFF).toInt(), (v and 0xFF).toInt())
    fun u64be(v: Long) = u32be(v ushr 32).u32be(v and 0xFFFFFFFFL)
    fun u16le(v: Int) = bytes(v and 0xFF, v shr 8 and 0xFF)
    fun u32le(v: Long) = bytes((v and 0xFF).toInt(), (v shr 8 and 0xFF).toInt(), (v shr 16 and 0xFF).toInt(), (v shr 24 and 0xFF).toInt())
    fun u64le(v: Long) = u32le(v and 0xFFFFFFFFL).u32le(v ushr 32)
    fun zeros(n: Int) = apply { repeat(n) { out.write(0) } }
    fun syncSafe(v: Int) = bytes(v shr 21 and 0x7F, v shr 14 and 0x7F, v shr 7 and 0x7F, v and 0x7F)
    fun toByteArray(): ByteArray = out.toByteArray()
    val size: Int get() = out.size()
}

fun bin(build: Bin.() -> Unit): ByteArray = Bin().apply(build).toByteArray()

object TestFiles {
    val CP1251: Charset = Charset.forName("windows-1251")

    /** Крошечная «картинка»: правильное начало JPEG и немного данных, в том числе байты FF 00 и FF E0. */
    val JPEG: ByteArray = bin { bytes(0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10).ascii("JFIF").bytes(0, 0xFF, 0x00, 0xFF, 0xE0, 0xFF, 0xFF, 0x00, 1, 2, 3, 0xFF, 0xD9) }
    val PNG: ByteArray = bin { bytes(0x89).ascii("PNG").bytes(0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4, 5) }

    // ---------- MP3 ----------

    /** Кадр MPEG-1 Layer III, 128 кбит/с, 44,1 кГц, стерео: 417 байт. */
    fun mp3Frame(first: Boolean = false, xingFrames: Int? = null): ByteArray = bin {
        bytes(0xFF, 0xFB, 0x90, 0x00)
        val body = ByteArray(417 - 4)
        if (first && xingFrames != null) {
            val xing = bin { ascii("Xing").u32be(1).u32be(xingFrames.toLong()) }
            System.arraycopy(xing, 0, body, 32, xing.size)
        }
        raw(body)
    }

    fun mp3Audio(frames: Int, xingFrames: Int? = null): ByteArray = bin {
        for (i in 0 until frames) raw(mp3Frame(first = i == 0, xingFrames = xingFrames))
    }

    // ---------- ID3v2 ----------

    fun id3v23Frame(id: String, data: ByteArray, flags: Int = 0): ByteArray = bin { ascii(id).u32be(data.size.toLong()).u16be(flags).raw(data) }

    fun id3v24Frame(id: String, data: ByteArray, flags: Int = 0): ByteArray = bin { ascii(id).syncSafe(data.size).u16be(flags).raw(data) }

    fun id3v22Frame(id: String, data: ByteArray): ByteArray = bin { ascii(id).u24be(data.size).raw(data) }

    fun id3Tag(major: Int, flags: Int, body: ByteArray, footer: Boolean = false): ByteArray = bin {
        ascii("ID3").bytes(major, 0, flags).syncSafe(body.size).raw(body)
        if (footer) ascii("3DI").bytes(major, 0, flags).syncSafe(body.size)
    }

    fun textLatin1(s: String, charset: Charset = Charsets.ISO_8859_1): ByteArray = bin { bytes(0).text(s, charset) }
    fun textUtf16(s: String): ByteArray = bin { bytes(1, 0xFF, 0xFE).text(s, Charsets.UTF_16LE) }
    fun textUtf16Be(s: String): ByteArray = bin { bytes(2).text(s, Charsets.UTF_16BE) }
    fun textUtf8(s: String): ByteArray = bin { bytes(3).text(s) }

    fun apic(mime: String, type: Int, description: String, data: ByteArray): ByteArray =
        bin { bytes(3).ascii(mime).bytes(0, type).text(description).bytes(0).raw(data) }

    fun txxx(name: String, value: String): ByteArray = bin { bytes(3).text(name).bytes(0).text(value) }

    /** Вставляет 00 после каждого FF, за которым идёт 00 или байт ≥ E0 (unsynchronisation). */
    fun unsynchronise(data: ByteArray): ByteArray = bin {
        for (i in data.indices) {
            bytes(data[i].toInt() and 0xFF)
            if (data[i] == 0xFF.toByte() && (i + 1 == data.size || data[i + 1] == 0.toByte() || (data[i + 1].toInt() and 0xE0) == 0xE0)) bytes(0)
        }
    }

    fun id3v1(title: String, artist: String, album: String, year: String, comment: String, track: Int?, genre: Int, charset: Charset = CP1251): ByteArray = bin {
        fun field(s: String, n: Int) { val b = s.toByteArray(charset); raw(b.copyOf(n)) }
        ascii("TAG")
        field(title, 30); field(artist, 30); field(album, 30); field(year, 4)
        if (track != null) { field(comment, 28); bytes(0, track) } else field(comment, 30)
        bytes(genre)
    }

    // ---------- MP4 ----------

    fun atom(type: String, body: ByteArray): ByteArray = bin { u32be(8L + body.size).text(type, Charsets.ISO_8859_1).raw(body) }
    fun atom(type: String, vararg children: ByteArray): ByteArray = atom(type, bin { for (c in children) raw(c) })
    fun mp4Data(kind: Int, payload: ByteArray): ByteArray = atom("data", bin { u32be(kind.toLong()).u32be(0).raw(payload) })
    fun mp4Text(name: String, value: String): ByteArray = atom(name, mp4Data(1, value.toByteArray()))

    fun mvhd(version: Int, timescale: Long, duration: Long): ByteArray = atom("mvhd", bin {
        bytes(version, 0, 0, 0)
        if (version == 1) { u64be(0); u64be(0); u32be(timescale); u64be(duration) } else { u32be(0); u32be(0); u32be(timescale); u32be(duration) }
        zeros(80)
    })

    fun trak(handler: String, channels: Int = 2, sampleRate: Int = 44100): ByteArray {
        val hdlr = atom("hdlr", bin { u32be(0).u32be(0).ascii(handler).zeros(12).ascii("x").bytes(0) })
        val entry = bin {
            u32be(36).ascii(if (handler == "soun") "mp4a" else "avc1").zeros(6).u16be(1)
            zeros(8).u16be(channels).u16be(16).u32be(0).u32be(sampleRate.toLong() shl 16)
        }
        val stsd = atom("stsd", bin { u32be(0).u32be(1).raw(entry) })
        return atom("trak", atom("mdia", hdlr, atom("minf", atom("stbl", stsd))))
    }

    fun mp4(moovChildren: List<ByteArray>, ilst: List<ByteArray>, metaHasVersion: Boolean = true, bigMdatFirst: Boolean = false): ByteArray = bin {
        raw(atom("ftyp", bin { ascii("M4A ").u32be(0).ascii("isomM4A ") }))
        if (bigMdatFirst) { u32be(1).ascii("mdat").u64be(16L + 100).zeros(100) }
        val metaBody = bin {
            if (metaHasVersion) u32be(0)
            raw(atom("hdlr", bin { u32be(0).u32be(0).ascii("mdir").ascii("appl").zeros(9) }))
            raw(atom("ilst", *ilst.toTypedArray()))
        }
        raw(atom("moov", *(moovChildren + atom("udta", atom("meta", metaBody))).toTypedArray()))
        if (!bigMdatFirst) raw(atom("mdat", ByteArray(64)))
    }

    // ---------- Vorbis comments / FLAC / Ogg ----------

    fun vorbisComments(vararg pairs: Pair<String, String>): ByteArray = bin {
        val vendor = "slyx test"
        u32le(vendor.length.toLong()).ascii(vendor).u32le(pairs.size.toLong())
        for ((k, v) in pairs) { val b = "$k=$v".toByteArray(); u32le(b.size.toLong()).raw(b) }
    }

    fun flacPicture(type: Int, mime: String, description: String, data: ByteArray): ByteArray = bin {
        u32be(type.toLong()).u32be(mime.length.toLong()).ascii(mime)
        val d = description.toByteArray(); u32be(d.size.toLong()).raw(d)
        u32be(1).u32be(1).u32be(24).u32be(0).u32be(data.size.toLong()).raw(data)
    }

    fun flacBlock(type: Int, body: ByteArray, last: Boolean = false): ByteArray = bin { bytes(type or if (last) 0x80 else 0).u24be(body.size).raw(body) }

    fun flacStreamInfo(sampleRate: Int, channels: Int, bits: Int, totalSamples: Long): ByteArray = bin {
        u16be(4096).u16be(4096).u24be(0).u24be(0)
        val packed = (sampleRate.toLong() shl 44) or ((channels - 1).toLong() shl 41) or ((bits - 1).toLong() shl 36) or totalSamples
        u64be(packed)
        zeros(16)
    }

    /** Раскладывает пакеты по страницам Ogg (до [segmentsPerPage] сегментов на страницу). */
    fun oggPages(serial: Long, packets: List<ByteArray>, lastGranule: Long, segmentsPerPage: Int = 255): ByteArray = bin {
        val lacing = ArrayList<Int>()
        val data = ByteArrayOutputStream()
        for (p in packets) {
            var left = p.size
            while (left >= 255) { lacing += 255; left -= 255 }
            lacing += left
            data.write(p)
        }
        val all = data.toByteArray()
        var segment = 0
        var offset = 0
        var page = 0
        while (segment < lacing.size) {
            val count = minOf(segmentsPerPage, lacing.size - segment)
            val isLast = segment + count == lacing.size
            ascii("OggS").bytes(0, if (page == 0) 2 else 0)
            u64le(if (isLast) lastGranule else 0)
            u32le(serial).u32le(page.toLong()).u32le(0).bytes(count)
            var bodyLength = 0
            for (i in 0 until count) { bytes(lacing[segment + i]); bodyLength += lacing[segment + i] }
            raw(all.copyOfRange(offset, offset + bodyLength))
            offset += bodyLength
            segment += count
            page++
        }
    }

    fun vorbisIdent(channels: Int, sampleRate: Int): ByteArray = bin { bytes(1).ascii("vorbis").u32le(0).bytes(channels).u32le(sampleRate.toLong()).u32le(0).u32le(128000).u32le(0).bytes(0xB8, 1) }
    fun opusHead(channels: Int, preSkip: Int): ByteArray = bin { ascii("OpusHead").bytes(1, channels).u16le(preSkip).u32le(44100).u16le(0).bytes(0) }

    // ---------- RIFF ----------

    fun riffChunk(id: String, body: ByteArray): ByteArray = bin { ascii(id).u32le(body.size.toLong()).raw(body); if (body.size % 2 == 1) bytes(0) }

    fun wav(extraChunks: List<ByteArray>, dataBytes: Int, sampleRate: Int = 44100, channels: Int = 2): ByteArray {
        val fmt = riffChunk("fmt ", bin { u16le(1).u16le(channels).u32le(sampleRate.toLong()).u32le(sampleRate.toLong() * channels * 2).u16le(channels * 2).u16le(16) })
        val body = bin { ascii("WAVE").raw(fmt); for (c in extraChunks) raw(c); raw(riffChunk("data", ByteArray(dataBytes))) }
        return bin { ascii("RIFF").u32le(body.size.toLong()).raw(body) }
    }

    // ---------- Matroska ----------

    fun ebml(id: Long, body: ByteArray, unknownSize: Boolean = false): ByteArray = bin {
        val idBytes = when {
            id > 0xFFFFFF -> 4
            id > 0xFFFF -> 3
            id > 0xFF -> 2
            else -> 1
        }
        for (i in idBytes - 1 downTo 0) bytes((id shr (8 * i) and 0xFF).toInt())
        when {
            unknownSize -> bytes(0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF)
            body.size < 127 -> bytes(0x80 or body.size) // короткая запись размера в один байт
            else -> {
                bytes(0x01)
                u24be(0)
                u32be(body.size.toLong())
            }
        }
        raw(body)
    }

    // ---------- ADTS (AAC) ----------

    fun adtsFrame(sampleRateIndex: Int = 4, channelConfig: Int = 2, payloadBytes: Int = 40): ByteArray {
        val frameLen = 7 + payloadBytes
        return bin {
            bytes(0xFF, 0xF1) // syncword 12 bit 1s, ID=0 (MPEG-4), layer=00, protection_absent=1
            val b2 = (1 shl 6) or (sampleRateIndex shl 2) or ((channelConfig shr 2) and 0x01)
            val b3 = ((channelConfig and 0x03) shl 6) or ((frameLen shr 11) and 0x03)
            val b4 = (frameLen shr 3) and 0xFF
            val b5 = ((frameLen and 0x07) shl 5) or 0x1F
            val b6 = 0xFC
            bytes(b2, b3, b4, b5, b6)
            zeros(payloadBytes)
        }
    }

    fun adtsAudio(frames: Int = 10, sampleRateIndex: Int = 4, channelConfig: Int = 2): ByteArray = bin {
        for (i in 0 until frames) raw(adtsFrame(sampleRateIndex, channelConfig))
    }

    // ---------- AIFF ----------

    fun aiff(sampleRate: Int = 44100, channels: Int = 2, numFrames: Long = 44100, extraChunks: List<ByteArray> = emptyList()): ByteArray {
        // Encode 80-bit extended float for common sample rates
        val msb = 31 - Integer.numberOfLeadingZeros(sampleRate) // старший бит частоты
        val exp = 16383 + msb
        val mantissa = sampleRate.toLong() shl (63 - msb) // нормализованная мантисса: старший бит = 1
        val commBody = bin {
            u16be(channels)
            u32be(numFrames)
            u16be(16) // sample size 16-bit
            u16be(exp)
            u64be(mantissa)
        }
        val comm = bin { ascii("COMM").u32be(commBody.size.toLong()).raw(commBody) }
        val body = bin {
            ascii("AIFF")
            raw(comm)
            for (c in extraChunks) raw(c)
        }
        return bin { ascii("FORM").u32be(body.size.toLong()).raw(body) }
    }

    fun aiffTextChunk(id: String, text: String): ByteArray {
        val b = text.toByteArray(Charsets.ISO_8859_1)
        return bin {
            ascii(id).u32be(b.size.toLong()).raw(b)
            if (b.size % 2 == 1) bytes(0) // pad byte
        }
    }

    // ---------- WMA / ASF ----------

    fun wma(
        durationMs: Long = 60_000L,
        title: String? = null,
        artist: String? = null,
        album: String? = null,
        genre: String? = null,
        year: String? = null,
    ): ByteArray {
        val asfHeaderGuid = byteArrayOf(0x30, 0x26, 0xB2.toByte(), 0x75, 0x8E.toByte(), 0x66, 0xCF.toByte(), 0x11, 0xA6.toByte(), 0xD9.toByte(), 0x00, 0xAA.toByte(), 0x00, 0x62, 0xCE.toByte(), 0x6C)
        val filePropsGuid = byteArrayOf(0xA1.toByte(), 0xDC.toByte(), 0xAB.toByte(), 0x8C.toByte(), 0x47, 0xA9.toByte(), 0xCF.toByte(), 0x11, 0x8E.toByte(), 0xE4.toByte(), 0x00, 0xC0.toByte(), 0x0C, 0x20, 0x53, 0x65)
        val contentDescGuid = byteArrayOf(0x33, 0x26, 0xB2.toByte(), 0x75, 0x8E.toByte(), 0x66, 0xCF.toByte(), 0x11, 0xA6.toByte(), 0xD9.toByte(), 0x00, 0xAA.toByte(), 0x00, 0x62, 0xCE.toByte(), 0x6C)
        val extDescGuid = byteArrayOf(0x40, 0xA4.toByte(), 0xD0.toByte(), 0xD2.toByte(), 0x07, 0xE3.toByte(), 0xD2.toByte(), 0x11, 0x97.toByte(), 0xF0.toByte(), 0x00, 0xA0.toByte(), 0xC9.toByte(), 0x5E, 0xA8.toByte(), 0x50)

        val filePropsBody = bin {
            zeros(40) // broadcast id, file size, creation date, packets, uncompressed packets
            u64le(durationMs * 10_000L) // play duration in 100ns units
            u64le(0L) // preroll
            zeros(20)
        }
        val fileProps = bin { raw(filePropsGuid).u64le(filePropsBody.size + 24L).raw(filePropsBody) }

        val titleBytes = title?.let { (it + "\u0000").toByteArray(Charsets.UTF_16LE) } ?: ByteArray(0)
        val authorBytes = artist?.let { (it + "\u0000").toByteArray(Charsets.UTF_16LE) } ?: ByteArray(0)
        val contentDescBody = bin {
            u16le(titleBytes.size)
            u16le(authorBytes.size)
            u16le(0) // copyright len
            u16le(0) // desc len
            u16le(0) // rating len
            raw(titleBytes)
            raw(authorBytes)
        }
        val contentDesc = bin { raw(contentDescGuid).u64le(contentDescBody.size + 24L).raw(contentDescBody) }

        val extDescriptors = ArrayList<Pair<String, String>>()
        if (album != null) extDescriptors += "WM/AlbumTitle" to album
        if (genre != null) extDescriptors += "WM/Genre" to genre
        if (year != null) extDescriptors += "WM/Year" to year

        val extDescBody = bin {
            u16le(extDescriptors.size)
            for ((k, v) in extDescriptors) {
                val nameB = (k + "\u0000").toByteArray(Charsets.UTF_16LE)
                val valB = (v + "\u0000").toByteArray(Charsets.UTF_16LE)
                u16le(nameB.size)
                raw(nameB)
                u16le(0) // string type
                u16le(valB.size)
                raw(valB)
            }
        }
        val extDesc = bin { raw(extDescGuid).u64le(extDescBody.size + 24L).raw(extDescBody) }

        val headerBody = bin {
            raw(fileProps)
            raw(contentDesc)
            raw(extDesc)
        }

        return bin {
            raw(asfHeaderGuid)
            u64le(headerBody.size + 30L)
            u32le(3) // 3 sub-objects
            bytes(1, 2) // reserved
            raw(headerBody)
        }
    }

    // ---------- APE (Monkey's Audio) ----------

    fun ape(
        sampleRate: Int = 44100,
        channels: Int = 2,
        totalFrames: Int = 10,
        blocksPerFrame: Long = 4410,
        tags: Map<String, String> = emptyMap(),
    ): ByteArray {
        val apeHeader = bin {
            ascii("MAC ")
            u16le(3990) // version 3.99
            u16le(1000) // compression level
            u16le(0) // flags
            u32le(blocksPerFrame)
            u32le(blocksPerFrame) // final frame blocks
            u32le(totalFrames.toLong())
            u16le(16) // bits per sample
            u16le(channels)
            u32le(sampleRate.toLong())
        }

        val tagItems = bin {
            for ((k, v) in tags) {
                val valBytes = v.toByteArray(Charsets.UTF_8)
                u32le(valBytes.size.toLong())
                u32le(0L) // flags: utf-8 text
                text(k, Charsets.ISO_8859_1).bytes(0)
                raw(valBytes)
            }
        }

        val tagFooter = bin {
            ascii("APETAGEX")
            u32le(2000) // version
            u32le(tagItems.size + 32L) // tag size including footer
            u32le(tags.size.toLong())
            u32le(0L) // flags
            zeros(8)
        }

        return bin {
            raw(apeHeader)
            zeros(200) // audio payload
            raw(tagItems)
            raw(tagFooter)
        }
    }

    // ---------- MPEG-TS with PCR ----------

    fun mpegTsWithPcr(packetCount: Int, firstPcr: Long, lastPcr: Long, pid: Int = 0x100): ByteArray {
        fun makePacket(pcr: Long?): ByteArray = bin {
            bytes(0x47)
            bytes((pid shr 8) and 0x1F, pid and 0xFF)
            if (pcr != null) {
                bytes(0x30) // adaptation field and payload
                bytes(7) // adaptation field length
                bytes(0x10) // PCR flag set
                // 33-bit PCR base
                val p0 = (pcr shr 25) and 0xFF
                val p1 = (pcr shr 17) and 0xFF
                val p2 = (pcr shr 9) and 0xFF
                val p3 = (pcr shr 1) and 0xFF
                val p4 = ((pcr and 0x01) shl 7)
                bytes(p0.toInt(), p1.toInt(), p2.toInt(), p3.toInt(), p4.toInt(), 0)
                zeros(188 - 12)
            } else {
                bytes(0x10) // payload only
                zeros(188 - 4)
            }
        }

        return bin {
            raw(makePacket(firstPcr))
            for (i in 1 until packetCount - 1) {
                raw(makePacket(null))
            }
            if (packetCount > 1) {
                raw(makePacket(lastPcr))
            }
        }
    }
}
