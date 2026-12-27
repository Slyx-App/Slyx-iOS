// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

import com.yai.player.core.local.TestFiles.CP1251
import com.yai.player.core.local.TestFiles.JPEG
import com.yai.player.core.local.TestFiles.PNG
import com.yai.player.core.local.TestFiles.atom
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random

/** Битые и обрезанные файлы: разбор не падает, не зависает и не съедает память. */
class RobustnessTest {
    private fun samples(): Map<String, ByteArray> {
        val id3 = TestFiles.id3Tag(
            3, 0,
            bin {
                raw(TestFiles.id3v23Frame("TIT2", TestFiles.textUtf16("Название")))
                raw(TestFiles.id3v23Frame("TPE1", TestFiles.textLatin1("Исполнитель", CP1251)))
                raw(TestFiles.id3v23Frame("APIC", TestFiles.apic("image/jpeg", 3, "", JPEG)))
                raw(TestFiles.id3v23Frame("TXXX", TestFiles.txxx("replaygain_track_gain", "-5 dB")))
            },
        )
        val id3v24 = TestFiles.id3Tag(
            4, 0x40,
            bin {
                syncSafe(6).bytes(1, 0)
                raw(TestFiles.id3v24Frame("TIT2", TestFiles.textUtf8("Название")))
                raw(TestFiles.id3v24Frame("APIC", bin { syncSafe(50).raw(TestFiles.unsynchronise(TestFiles.apic("image/png", 3, "", PNG))) }, flags = 3))
            },
        )
        val ilst = listOf(
            TestFiles.mp4Text("©nam", "Название"),
            atom("trkn", TestFiles.mp4Data(0, bin { u16be(0).u16be(2).u16be(9).u16be(0) })),
            atom("covr", TestFiles.mp4Data(14, PNG)),
            atom("----", atom("mean", bin { u32be(0).ascii("com.apple.iTunes") }), atom("name", bin { u32be(0).ascii("replaygain_track_gain") }), TestFiles.mp4Data(1, "-3 dB".toByteArray())),
        )
        val comments = TestFiles.vorbisComments("TITLE" to "Название", "ARTIST" to "Исполнитель", "TRACKNUMBER" to "3/9", "REPLAYGAIN_TRACK_GAIN" to "-2 dB")
        val info = TestFiles.riffChunk("LIST", bin { ascii("INFO").raw(TestFiles.riffChunk("INAM", bin { text("Название", CP1251) })) })
        val mkvInfo = TestFiles.ebml(0x1549A966, bin { raw(TestFiles.ebml(0x2AD7B1, bin { u24be(1_000_000) })).raw(TestFiles.ebml(0x4489, bin { u32be(0x47B0D400) })) })
        val mkvTracks = TestFiles.ebml(0x1654AE6B, TestFiles.ebml(0xAE, TestFiles.ebml(0x83, byteArrayOf(1))))
        return linkedMapOf(
            "id3v23.mp3" to bin { raw(id3).raw(TestFiles.mp3Audio(8, xingFrames = 100)).raw(TestFiles.id3v1("Назв", "Исп", "Альб", "2001", "к", 3, 17)) },
            "id3v24.mp3" to bin { raw(id3v24).raw(TestFiles.mp3Audio(8)) },
            "a.m4a" to TestFiles.mp4(listOf(TestFiles.mvhd(0, 1000, 60_000), TestFiles.trak("soun")), ilst),
            "b.mp4" to TestFiles.mp4(listOf(TestFiles.mvhd(1, 1000, 60_000), TestFiles.trak("vide")), ilst, metaHasVersion = false, bigMdatFirst = true),
            "a.flac" to bin {
                ascii("fLaC")
                raw(TestFiles.flacBlock(0, TestFiles.flacStreamInfo(44100, 2, 16, 44100L * 60)))
                raw(TestFiles.flacBlock(4, comments))
                raw(TestFiles.flacBlock(6, TestFiles.flacPicture(3, "image/png", "", PNG), last = true))
                zeros(300)
            },
            "a.ogg" to bin {
                raw(TestFiles.oggPages(9, listOf(TestFiles.vorbisIdent(2, 44100)), 0))
                raw(TestFiles.oggPages(9, listOf(bin { bytes(3).ascii("vorbis").raw(comments).bytes(1) }, ByteArray(600)), 44100L * 60, segmentsPerPage = 2))
            },
            "a.opus" to bin {
                raw(TestFiles.oggPages(9, listOf(TestFiles.opusHead(2, 312)), 0))
                raw(TestFiles.oggPages(9, listOf(bin { ascii("OpusTags").raw(comments) }, ByteArray(300)), 48000L * 60))
            },
            "a.wav" to TestFiles.wav(listOf(info), dataBytes = 2000),
            "a.avi" to bin {
                val avih = TestFiles.riffChunk("avih", bin { u32le(40_000).zeros(12).u32le(1500).zeros(36) })
                val body = bin { ascii("AVI ").raw(TestFiles.riffChunk("LIST", bin { ascii("hdrl").raw(avih) })) }
                ascii("RIFF").u32le(body.size.toLong()).raw(body)
            },
            "a.mkv" to bin {
                raw(TestFiles.ebml(0x1A45DFA3, TestFiles.ebml(0x4282, "matroska".toByteArray())))
                raw(TestFiles.ebml(0x18538067, bin { raw(mkvInfo).raw(mkvTracks).raw(TestFiles.ebml(0x1F43B675, ByteArray(100))) }))
            },
            "a.aac" to TestFiles.adtsAudio(10),
            "a.aif" to TestFiles.aiff(44100, 2, 44100L * 60, listOf(TestFiles.aiffTextChunk("NAME", "Название"))),
            "a.wma" to TestFiles.wma(durationMs = 60_000L, title = "Название", artist = "Исполнитель"),
            "a.ape" to TestFiles.ape(44100, 2, 10, 4410, mapOf("Title" to "Название")),
            "a.ts" to TestFiles.mpegTsWithPcr(10, 90_000L, 90_000L * 60L),
        )
    }

    @Test
    fun everySampleIsReadableWhenIntact() {
        for ((name, bytes) in samples()) {
            val info = TagReader().read(ByteArraySource(bytes), name)
            assertNotNull(name, info)
            assertTrue(name, info!!.durationMillis != null && info.durationMillis!! > 0)
        }
    }

    /** Файл обрезан в любом месте: никаких исключений; чем больше осталось — тем больше удаётся прочитать. */
    @Test(timeout = 60_000)
    fun truncatedAtEveryByte() {
        val reader = TagReader()
        var parsed = 0
        for ((name, bytes) in samples()) {
            for (length in 0 until bytes.size) {
                val info = reader.read(ByteArraySource(bytes.copyOf(length)), name)
                if (info != null) parsed++
            }
        }
        assertTrue(parsed > 1000)
    }

    /** Случайно испорченные байты: никаких исключений и зависаний. */
    @Test(timeout = 120_000)
    fun randomCorruption() {
        val reader = TagReader()
        val random = Random(20261117)
        var runs = 0
        for ((name, bytes) in samples()) {
            for (round in 0 until 1500) {
                val broken = bytes.copyOf()
                val flips = 1 + random.nextInt(6)
                for (f in 0 until flips) {
                    val at = random.nextInt(broken.size)
                    broken[at] = when (random.nextInt(4)) {
                        0 -> 0xFF.toByte()
                        1 -> 0x00
                        2 -> 0x7F
                        else -> random.nextInt(256).toByte()
                    }
                }
                reader.read(ByteArraySource(broken), name)
                runs++
            }
        }
        assertEquals(samples().size * 1500, runs)
    }

    /** Заголовки обещают гигабайты: память под них не выделяется. */
    @Test(timeout = 20_000)
    fun hugeDeclaredSizesDoNotAllocate() {
        val reader = TagReader()
        val runtime = Runtime.getRuntime()
        val cases = listOf(
            // ID3v2 на 256 МБ в файле из 30 байт
            "a.mp3" to bin { ascii("ID3").bytes(3, 0, 0, 0x7F, 0x7F, 0x7F, 0x7F).zeros(20) },
            // кадр ID3 на 4 ГБ
            "b.mp3" to bin { raw(TestFiles.id3Tag(3, 0, bin { ascii("TIT2").u32be(0xFFFFFFF0L).u16be(0).bytes(1, 0x41, 0) })) },
            // атом MP4 с 64-битным размером на эксабайты
            "a.m4a" to bin { raw(atom("ftyp", bin { ascii("M4A ") })).u32be(1).ascii("moov").u64be(Long.MAX_VALUE).zeros(40) },
            // атом data на 2 ГБ внутри ilst
            "b.m4a" to TestFiles.mp4(listOf(TestFiles.mvhd(0, 1000, 1000)), listOf(bin { u32be(0x7FFFFFF0).ascii("covr").u32be(0x7FFFFFE8).ascii("data").zeros(8) })),
            // блок FLAC на 16 МБ в файле из 20 байт
            "a.flac" to bin { ascii("fLaC").bytes(4, 0xFF, 0xFF, 0xFF).zeros(12) },
            // комментарий Vorbis на 4 ГБ
            "b.flac" to bin { ascii("fLaC").raw(TestFiles.flacBlock(4, bin { u32le(0xFFFFFFFFL).zeros(8) }, last = true)) },
            // блок RIFF на 4 ГБ
            "a.wav" to bin { ascii("RIFF").u32le(0xFFFFFFFFL).ascii("WAVE").ascii("LIST").u32le(0xFFFFFFFFL).ascii("INFO").ascii("INAM").u32le(0xFFFFFFF0L).zeros(4) },
            // элемент EBML на петабайты
            "a.mkv" to bin { bytes(0x1A, 0x45, 0xDF, 0xA3, 0x01, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE).zeros(20) },
        )
        System.gc()
        val before = runtime.totalMemory() - runtime.freeMemory()
        for ((name, bytes) in cases) reader.read(ByteArraySource(bytes), name)
        val after = runtime.totalMemory() - runtime.freeMemory()
        assertTrue("memory grew by ${(after - before) / 1024} KB", after - before < 32L * 1024 * 1024)
    }

    /** Петли и самоссылки: страницы и блоки нулевой длины не дают бесконечного цикла. */
    @Test(timeout = 20_000)
    fun zeroLengthStructuresDoNotLoop() {
        val reader = TagReader()
        // тысячи атомов MP4 по 8 байт
        reader.read(ByteArraySource(bin { raw(atom("ftyp", ByteArray(4))); repeat(100_000) { u32be(8).ascii("free") } }), "a.mp4")
        // атом с размером меньше заголовка
        assertNotNull(reader.read(ByteArraySource(bin { raw(atom("ftyp", ByteArray(4))).u32be(3).ascii("moov").zeros(100) }), "a.mp4"))
        // страницы Ogg без сегментов
        reader.read(ByteArraySource(bin { repeat(50_000) { ascii("OggS").zeros(23) } }), "a.ogg")
        // блоки FLAC нулевой длины
        reader.read(ByteArraySource(bin { ascii("fLaC"); repeat(100_000) { bytes(1, 0, 0, 0) } }), "a.flac")
        // блоки RIFF нулевой длины
        reader.read(ByteArraySource(bin { ascii("RIFF").u32le(100).ascii("WAVE"); repeat(100_000) { ascii("junk").u32le(0) } }), "a.wav")
        // кадры ID3 нулевой длины
        reader.read(ByteArraySource(bin { raw(TestFiles.id3Tag(3, 0, bin { repeat(50_000) { ascii("TIT2").u32be(0).u16be(0) } })) }), "a.mp3")
        // элементы EBML нулевой длины
        reader.read(ByteArraySource(bin { raw(TestFiles.ebml(0x1A45DFA3, ByteArray(0))).raw(TestFiles.ebml(0x18538067, bin { repeat(100_000) { bytes(0xEC, 0x80) } })) }), "a.mkv")
    }

    /** Источник, который отдаёт данные по одному байту и ломается на середине. */
    @Test
    fun slowAndFailingSources() {
        val bytes = samples().getValue("a.flac")
        val trickle = object : ByteSource {
            override val size: Long = bytes.size.toLong()
            override fun read(position: Long, target: ByteArray, offset: Int, length: Int): Int {
                if (position >= bytes.size) return -1
                target[offset] = bytes[position.toInt()]
                return 1
            }
        }
        assertEquals("Название", TagReader().read(trickle, "a.flac")!!.tags.title)

        val lying = object : ByteSource {
            override val size: Long = bytes.size.toLong() * 10 // размер завышен: данных на самом деле меньше
            override fun read(position: Long, target: ByteArray, offset: Int, length: Int): Int = ByteArraySource(bytes).read(position, target, offset, length)
        }
        assertNotNull(TagReader().read(lying, "a.flac"))
        assertNull(TagReader().read(object : ByteSource {
            override val size: Long = 1000
            override fun read(position: Long, target: ByteArray, offset: Int, length: Int): Int = -1
        }, "a.flac"))
    }
}
