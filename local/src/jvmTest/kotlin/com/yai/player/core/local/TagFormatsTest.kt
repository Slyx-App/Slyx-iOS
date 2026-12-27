// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

import com.yai.player.core.local.TestFiles.CP1251
import com.yai.player.core.local.TestFiles.JPEG
import com.yai.player.core.local.TestFiles.PNG
import com.yai.player.core.local.TestFiles.apic
import com.yai.player.core.local.TestFiles.atom
import com.yai.player.core.local.TestFiles.id3Tag
import com.yai.player.core.local.TestFiles.id3v22Frame
import com.yai.player.core.local.TestFiles.id3v23Frame
import com.yai.player.core.local.TestFiles.id3v24Frame
import com.yai.player.core.local.TestFiles.mp3Audio
import com.yai.player.core.local.TestFiles.mp4Data
import com.yai.player.core.local.TestFiles.mp4Text
import com.yai.player.core.local.TestFiles.textLatin1
import com.yai.player.core.local.TestFiles.textUtf16
import com.yai.player.core.local.TestFiles.textUtf16Be
import com.yai.player.core.local.TestFiles.textUtf8
import com.yai.player.core.local.TestFiles.txxx
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Base64

class TagFormatsTest {
    private fun read(bytes: ByteArray, name: String? = null, limits: ReadLimits = ReadLimits()): MediaInfo =
        TagReader(limits).read(ByteArraySource(bytes), name) ?: throw AssertionError("file was not recognised")

    // ---------- ID3v2.3 ----------

    private fun id3v23File(): ByteArray {
        val frames = bin {
            raw(id3v23Frame("TIT2", textUtf16("Группа крови")))
            raw(id3v23Frame("TPE1", textLatin1("Кино", CP1251))) // «Latin-1» по метке, cp1251 на деле
            raw(id3v23Frame("TALB", textUtf16Be("Группа крови (альбом)")))
            raw(id3v23Frame("TPE2", textLatin1("Kino")))
            raw(id3v23Frame("TRCK", textLatin1("3/11")))
            raw(id3v23Frame("TPOS", textLatin1("1/2")))
            raw(id3v23Frame("TYER", textLatin1("1988")))
            raw(id3v23Frame("TCON", textLatin1("(17)")))
            raw(id3v23Frame("TCOM", textUtf16("Виктор Цой")))
            raw(id3v23Frame("COMM", bin { bytes(0).ascii("rus").bytes(0).text("Переиздание", CP1251) }))
            raw(id3v23Frame("COMM", bin { bytes(0).ascii("eng").ascii("iTunNORM").bytes(0).ascii(" 0000 0000") }))
            raw(id3v23Frame("TXXX", txxx("replaygain_track_gain", "-7.25 dB")))
            raw(id3v23Frame("TXXX", txxx("REPLAYGAIN_TRACK_PEAK", "0.988553")))
            raw(id3v23Frame("TXXX", txxx("replaygain_album_gain", "+1.5 dB")))
            raw(id3v23Frame("APIC", apic("image/jpeg", 0, "back", byteArrayOf(9, 9, 9))))
            raw(id3v23Frame("APIC", apic("image/jpeg", 3, "Обложка", JPEG)))
            raw(id3v23Frame("ZZZZ", byteArrayOf(1, 2, 3))) // незнакомый кадр пропускается
            raw(id3v23Frame("TENC", textLatin1("x"), flags = 0x0080)) // сжатый кадр пропускается
            zeros(64) // заполнитель
        }
        return bin { raw(id3Tag(3, 0, frames)).raw(mp3Audio(100)) }
    }

    @Test
    fun readsId3v23WithMixedEncodings() {
        val info = read(id3v23File())
        assertEquals(MediaFormat.MP3, info.format)
        assertEquals(MediaKind.AUDIO, info.kind)
        val t = info.tags
        assertEquals("Группа крови", t.title)
        assertEquals("Кино", t.artist)
        assertEquals("Группа крови (альбом)", t.album)
        assertEquals("Kino", t.albumArtist)
        assertEquals(3, t.trackNumber)
        assertEquals(11, t.trackTotal)
        assertEquals(1, t.discNumber)
        assertEquals(2, t.discTotal)
        assertEquals(1988, t.year)
        assertEquals("Rock", t.genre)
        assertEquals("Виктор Цой", t.composer)
        assertEquals("Переиздание", t.comment)
        assertEquals(ReplayGain(trackGainDb = -7.25, trackPeak = 0.988553, albumGainDb = 1.5), t.replayGain)
        assertTrue(t.hasPicture)
        assertEquals(2, t.pictures.size)
        // передняя обложка — первой, хотя в файле она вторая
        assertTrue(t.pictures[0].isFrontCover)
        assertEquals("image/jpeg", t.pictures[0].mimeType)
        assertEquals("Обложка", t.pictures[0].description)
        assertArrayEquals(JPEG, t.pictures[0].data)
        assertFalse(info.damaged)
        // 100 кадров по 1152 отсчёта при 44,1 кГц = 2,612 с
        assertEquals(44100, info.sampleRate)
        assertEquals(2, info.channels)
        assertEquals(128, info.bitrateKbps)
        assertEquals(2606.0, info.durationMillis!!.toDouble(), 10.0)
    }

    @Test
    fun picturesCanBeSkippedToSaveMemory() {
        val info = read(id3v23File(), limits = ReadLimits(readPictures = false))
        assertTrue(info.tags.hasPicture)
        assertTrue(info.tags.pictures.isEmpty())
        assertEquals("Группа крови", info.tags.title)
        val small = read(id3v23File(), limits = ReadLimits(maxPictureBytes = 8))
        assertEquals(listOf(3), small.tags.pictures.map { it.data.size }) // большая пропущена, маленькая прочитана
    }

    // ---------- ID3v2.4 ----------

    @Test
    fun readsId3v24WithExtendedHeaderFooterAndFrameFlags() {
        val unsyncPicture = TestFiles.unsynchronise(apic("image/png", 3, "", bin { raw(PNG).bytes(0xFF, 0x00, 0xFF, 0xE0, 0xFF) }))
        val frames = bin {
            syncSafe(6).bytes(1, 0) // расширенный заголовок: размер 6 вместе с полем размера
            raw(id3v24Frame("TIT2", textUtf8("Звезда по имени Солнце")))
            raw(id3v24Frame("TPE1", bin { bytes(3).text("Кино").bytes(0).text("Виктор Цой") })) // два значения
            raw(id3v24Frame("TDRC", textUtf8("1989-08-29")))
            raw(id3v24Frame("TCON", textUtf8("17")))
            raw(id3v24Frame("TRCK", textUtf8("7")))
            raw(id3v24Frame("TLEN", textUtf8("225000")))
            // кадр с unsynchronisation и указателем длины
            raw(id3v24Frame("APIC", bin { syncSafe(999).raw(unsyncPicture) }, flags = 0x0003))
            raw(id3v24Frame("TALB", bin { bytes(0x41).raw(textUtf8("Альбом")) }, flags = 0x0040)) // с байтом группы
            raw(id3v24Frame("TPE2", textUtf8("зашифровано"), flags = 0x0004)) // шифрование — пропустить
        }
        val file = bin { raw(id3Tag(4, 0x40 or 0x10, frames, footer = true)).raw(mp3Audio(10)) }
        val info = read(file)
        val t = info.tags
        assertEquals("Звезда по имени Солнце", t.title)
        assertEquals("Кино", t.artist)
        assertEquals(1989, t.year)
        assertEquals("Rock", t.genre)
        assertEquals(7, t.trackNumber)
        assertNull(t.trackTotal)
        assertEquals("Альбом", t.album)
        assertNull(t.albumArtist)
        assertEquals(225000L, info.durationMillis) // TLEN важнее подсчёта по кадрам
        val picture = t.pictures.single()
        assertEquals("image/png", picture.mimeType)
        assertArrayEquals(bin { raw(PNG).bytes(0xFF, 0x00, 0xFF, 0xE0, 0xFF) }, picture.data)
        assertEquals(44100, info.sampleRate) // звук найден после нижнего колонтитула тега
    }

    @Test
    fun toleratesPlainFrameSizesInId3v24() {
        // старые версии iTunes писали в v2.4 обычные, а не «семибитные» размеры; разница видна от 128 байт
        val longTitle = "Очень длинное название песни, которое занимает заметно больше ста двадцати восьми байт в кодировке UTF-8, чтобы размер разошёлся"
        val titleData = textUtf8(longTitle)
        assertTrue(titleData.size > 200)
        val frames = bin {
            ascii("TIT2").u32be(titleData.size.toLong()).u16be(0).raw(titleData)
            raw(id3v24Frame("TPE1", textUtf8("Исполнитель")))
        }
        val t = read(bin { raw(id3Tag(4, 0, frames)).raw(mp3Audio(3)) }).tags
        assertEquals(longTitle, t.title)
        assertEquals("Исполнитель", t.artist)
    }

    // ---------- ID3v2.3 с unsynchronisation всего тега ----------

    @Test
    fun readsWholeTagUnsynchronisation() {
        val frames = bin {
            raw(id3v23Frame("TIT2", textUtf16("Ёлка"))) // UTF-16 с меткой FF FE — сама попадает под unsynchronisation
            raw(id3v23Frame("APIC", apic("image/jpeg", 3, "", JPEG)))
        }
        val encoded = TestFiles.unsynchronise(frames)
        assertTrue(encoded.size > frames.size)
        val info = read(bin { raw(id3Tag(3, 0x80, encoded)).raw(mp3Audio(5)) })
        assertEquals("Ёлка", info.tags.title)
        assertArrayEquals(JPEG, info.tags.pictures.single().data)
    }

    @Test
    fun readsId3v23ExtendedHeader() {
        val frames = bin {
            u32be(6).u16be(0).u32be(0) // расширенный заголовок v2.3: размер 6 без учёта самого поля
            raw(id3v23Frame("TIT2", textLatin1("Title")))
        }
        assertEquals("Title", read(bin { raw(id3Tag(3, 0x40, frames)).raw(mp3Audio(5)) }).tags.title)
    }

    // ---------- ID3v2.2 ----------

    @Test
    fun readsId3v22() {
        val frames = bin {
            raw(id3v22Frame("TT2", textLatin1("Перемен", CP1251)))
            raw(id3v22Frame("TP1", textUtf16("Кино")))
            raw(id3v22Frame("TAL", textLatin1("Last Hero")))
            raw(id3v22Frame("TRK", textLatin1("5")))
            raw(id3v22Frame("TYE", textLatin1("1989")))
            raw(id3v22Frame("TCO", textLatin1("(13)Synth-pop")))
            raw(id3v22Frame("PIC", bin { bytes(0).ascii("PNG").bytes(3, 0).raw(PNG) }))
        }
        val t = read(bin { raw(id3Tag(2, 0, frames)).raw(mp3Audio(5)) }).tags
        assertEquals("Перемен", t.title)
        assertEquals("Кино", t.artist)
        assertEquals("Last Hero", t.album)
        assertEquals(5, t.trackNumber)
        assertEquals(1989, t.year)
        assertEquals("Synth-pop", t.genre)
        assertEquals("image/png", t.pictures.single().mimeType)
        assertArrayEquals(PNG, t.pictures.single().data)
    }

    // ---------- ID3v1 ----------

    @Test
    fun readsId3v1InCp1251() {
        val file = bin { raw(mp3Audio(50)).raw(TestFiles.id3v1("Кукушка", "Кино", "Чёрный альбом", "1990", "комментарий", 4, 17)) }
        val info = read(file, "song.mp3")
        val t = info.tags
        assertEquals("Кукушка", t.title)
        assertEquals("Кино", t.artist)
        assertEquals("Чёрный альбом", t.album)
        assertEquals(1990, t.year)
        assertEquals("комментарий", t.comment)
        assertEquals(4, t.trackNumber)
        assertEquals("Rock", t.genre)
        // хвостовой тег не считается звуком: 50 кадров = 1,306 с
        assertEquals(1303.0, info.durationMillis!!.toDouble(), 5.0)
    }

    @Test
    fun id3v2FieldsWinOverId3v1() {
        val frames = bin { raw(id3v23Frame("TIT2", textUtf16("Из второго тега"))) }
        val file = bin {
            raw(id3Tag(3, 0, frames)).raw(mp3Audio(5))
            raw(TestFiles.id3v1("Из первого", "Artist One", "", "", "", null, 255, Charsets.ISO_8859_1))
        }
        val t = read(file).tags
        assertEquals("Из второго тега", t.title)
        assertEquals("Artist One", t.artist) // чего нет во втором теге, берётся из первого
        assertNull(t.genre)
        assertNull(t.trackNumber)
    }

    @Test
    fun usesXingFrameCountForVbr() {
        val info = read(TestFiles.mp3Audio(20, xingFrames = 9000), "vbr.mp3")
        // 9000 кадров × 1152 / 44100 = 235,1 с — по заголовку Xing, а не по размеру файла
        assertEquals(235102L, info.durationMillis)
        assertEquals(MediaFormat.MP3, info.format)
    }

    @Test
    fun mpegHeaderTables() {
        // MPEG-1 Layer III 128 кбит/с 44,1 кГц стерео
        val a = Mp3.header(0xFFFB9000L)!!
        assertEquals(listOf(1, 3, 128, 44100, 2, 417, 1152), listOf(a.version, a.layer, a.bitrateKbps, a.sampleRate, a.channels, a.length, a.samples))
        // MPEG-2 Layer III 64 кбит/с 22,05 кГц моно
        val b = Mp3.header(0xFFF380C0L)!!
        assertEquals(listOf(2, 3, 64, 22050, 1, 208, 576), listOf(b.version, b.layer, b.bitrateKbps, b.sampleRate, b.channels, b.length, b.samples))
        // MPEG-1 Layer II 192 кбит/с 48 кГц
        val c = Mp3.header(0xFFFDA400L)!!
        assertEquals(listOf(1, 2, 192, 48000, 576), listOf(c.version, c.layer, c.bitrateKbps, c.sampleRate, c.length))
        assertNull(Mp3.header(0xFFFFFFFFL)) // запрещённые значения
        assertNull(Mp3.header(0x12345678L))
    }

    // ---------- MP4 ----------

    private fun m4a(metaHasVersion: Boolean = true, bigMdatFirst: Boolean = false, mvhdVersion: Int = 0, video: Boolean = false): ByteArray {
        val ilst = listOf(
            mp4Text("©nam", "Последний герой"),
            mp4Text("©ART", "Кино"),
            mp4Text("©alb", "Ночь"),
            mp4Text("aART", "Кино (группа)"),
            mp4Text("©day", "1986-01-01T00:00:00Z"),
            mp4Text("©wrt", "В. Цой"),
            atom("trkn", mp4Data(0, bin { u16be(0).u16be(2).u16be(9).u16be(0) })),
            atom("disk", mp4Data(0, bin { u16be(0).u16be(1).u16be(1) })),
            atom("gnre", mp4Data(0, bin { u16be(18) })), // номер жанра ID3 + 1 → Rock
            atom("covr", mp4Data(14, PNG), mp4Data(13, JPEG)),
            atom("----", atom("mean", bin { u32be(0).ascii("com.apple.iTunes") }), atom("name", bin { u32be(0).ascii("replaygain_track_gain") }), mp4Data(1, "-3.40 dB".toByteArray())),
            atom("zzzz", mp4Data(1, "unknown".toByteArray())),
        )
        val tracks = if (video) listOf(TestFiles.trak("vide"), TestFiles.trak("soun", 6, 48000)) else listOf(TestFiles.trak("soun", 2, 44100))
        return TestFiles.mp4(listOf(TestFiles.mvhd(mvhdVersion, 1000, 245_500)) + tracks, ilst, metaHasVersion, bigMdatFirst)
    }

    @Test
    fun readsMp4Tags() {
        val info = read(m4a(), "song.m4a")
        assertEquals(MediaFormat.MP4, info.format)
        assertEquals(MediaKind.AUDIO, info.kind)
        assertEquals(245_500L, info.durationMillis)
        assertEquals(44100, info.sampleRate)
        assertEquals(2, info.channels)
        val t = info.tags
        assertEquals("Последний герой", t.title)
        assertEquals("Кино", t.artist)
        assertEquals("Ночь", t.album)
        assertEquals("Кино (группа)", t.albumArtist)
        assertEquals(1986, t.year)
        assertEquals("В. Цой", t.composer)
        assertEquals(2, t.trackNumber)
        assertEquals(9, t.trackTotal)
        assertEquals(1, t.discNumber)
        assertEquals("Rock", t.genre)
        assertEquals(-3.4, t.replayGain!!.trackGainDb!!, 1e-9)
        assertEquals(listOf("image/png", "image/jpeg"), t.pictures.map { it.mimeType })
        assertArrayEquals(PNG, t.pictures[0].data)
        assertFalse(info.damaged)
    }

    @Test
    fun readsMp4Variants() {
        // старый QuickTime: атом meta без поля версии
        assertEquals("Последний герой", read(m4a(metaHasVersion = false)).tags.title)
        // большой mdat с 64-битным размером перед moov; mvhd версии 1
        val big = read(m4a(bigMdatFirst = true, mvhdVersion = 1))
        assertEquals("Кино", big.tags.artist)
        assertEquals(245_500L, big.durationMillis)
        // видеодорожка делает файл видео
        val video = read(m4a(video = true), "film.mp4")
        assertEquals(MediaKind.VIDEO, video.kind)
        assertEquals(245_500L, video.durationMillis)
        assertEquals(6, video.channels)
    }

    // ---------- FLAC ----------

    private fun flac(withId3Prefix: Boolean = false): ByteArray = bin {
        if (withId3Prefix) raw(id3Tag(4, 0, bin { raw(id3v24Frame("TIT2", textUtf8("Из ID3 перед FLAC"))) }))
        ascii("fLaC")
        raw(TestFiles.flacBlock(0, TestFiles.flacStreamInfo(96000, 2, 24, 96000L * 200)))
        raw(TestFiles.flacBlock(1, ByteArray(40))) // заполнитель
        raw(
            TestFiles.flacBlock(
                4,
                TestFiles.vorbisComments(
                    "TITLE" to "Спокойная ночь", "artist" to "Кино", "Album" to "Группа крови", "ALBUMARTIST" to "Кино",
                    "DATE" to "1988-01-05", "TRACKNUMBER" to "11", "TRACKTOTAL" to "11", "DISCNUMBER" to "1/1", "GENRE" to "Рок",
                    "COMPOSER" to "Цой", "DESCRIPTION" to "ремастер",
                    "REPLAYGAIN_TRACK_GAIN" to "-9.12 dB", "REPLAYGAIN_TRACK_PEAK" to "1.000000",
                    "REPLAYGAIN_ALBUM_GAIN" to "-8.00 dB", "REPLAYGAIN_ALBUM_PEAK" to "0.99",
                    "NOEQUALSIGN" to "",
                ),
            ),
        )
        raw(TestFiles.flacBlock(6, TestFiles.flacPicture(3, "image/png", "Перед", PNG), last = true))
        zeros(5000) // «звук»
    }

    @Test
    fun readsFlac() {
        val info = read(flac(), "a.flac")
        assertEquals(MediaFormat.FLAC, info.format)
        assertEquals(96000, info.sampleRate)
        assertEquals(2, info.channels)
        assertEquals(200_000L, info.durationMillis)
        val t = info.tags
        assertEquals("Спокойная ночь", t.title)
        assertEquals("Кино", t.artist)
        assertEquals("Группа крови", t.album)
        assertEquals("Кино", t.albumArtist)
        assertEquals(1988, t.year)
        assertEquals(11, t.trackNumber)
        assertEquals(11, t.trackTotal)
        assertEquals(1, t.discNumber)
        assertEquals(1, t.discTotal)
        assertEquals("Рок", t.genre)
        assertEquals("Цой", t.composer)
        assertEquals("ремастер", t.comment)
        assertEquals(ReplayGain(-9.12, 1.0, -8.0, 0.99), t.replayGain)
        assertEquals("Перед", t.pictures.single().description)
        assertArrayEquals(PNG, t.pictures.single().data)
    }

    @Test
    fun readsFlacBehindId3Tag() {
        val info = read(flac(withId3Prefix = true))
        assertEquals(MediaFormat.FLAC, info.format)
        assertEquals("Из ID3 перед FLAC", info.tags.title) // тег в начале файла прочитан первым
        assertEquals("Кино", info.tags.artist)
        assertEquals(200_000L, info.durationMillis)
    }

    // ---------- Ogg ----------

    @Test
    fun readsOggVorbisAcrossManyPages() {
        val longComment = "Длинный комментарий. ".repeat(400) // ~16 КБ: пакет комментариев займёт много сегментов и страниц
        val comments = bin {
            bytes(3).ascii("vorbis")
            raw(TestFiles.vorbisComments("TITLE" to "Алюминиевые огурцы", "ARTIST" to "Кино", "ALBUM" to "45", "DATE" to "1982", "TRACKNUMBER" to "2", "COMMENT" to longComment))
            bytes(1)
        }
        val setup = bin { bytes(5).ascii("vorbis").zeros(300) }
        val file = bin {
            raw(TestFiles.oggPages(777, listOf(TestFiles.vorbisIdent(2, 44100)), 0))
            raw(TestFiles.oggPages(777, listOf(comments, setup, ByteArray(2000)), lastGranule = 44100L * 183, segmentsPerPage = 20))
        }
        val info = read(file, "a.ogg")
        assertEquals(MediaFormat.OGG_VORBIS, info.format)
        assertEquals(44100, info.sampleRate)
        assertEquals(2, info.channels)
        assertEquals(183_000L, info.durationMillis)
        assertEquals("Алюминиевые огурцы", info.tags.title)
        assertEquals("Кино", info.tags.artist)
        assertEquals("45", info.tags.album)
        assertEquals(1982, info.tags.year)
        assertEquals(2, info.tags.trackNumber)
        assertEquals(longComment.trim(), info.tags.comment)
    }

    @Test
    fun readsOpusWithR128GainAndEmbeddedPicture() {
        val picture = Base64.getEncoder().encodeToString(TestFiles.flacPicture(3, "image/jpeg", "", JPEG))
        val tags = bin {
            ascii("OpusTags")
            raw(TestFiles.vorbisComments("TITLE" to "Мама, мы все тяжело больны", "ARTIST" to "Кино", "R128_TRACK_GAIN" to "-1280", "METADATA_BLOCK_PICTURE" to picture))
        }
        val file = bin {
            raw(TestFiles.oggPages(5, listOf(TestFiles.opusHead(2, 312)), 0))
            raw(TestFiles.oggPages(5, listOf(tags, ByteArray(500)), lastGranule = 312 + 48000L * 61))
        }
        val info = read(file, "a.opus")
        assertEquals(MediaFormat.OGG_OPUS, info.format)
        assertEquals(48000, info.sampleRate)
        assertEquals(61_000L, info.durationMillis) // начальный пропуск (pre-skip) вычтен
        assertEquals("Мама, мы все тяжело больны", info.tags.title)
        // −1280/256 = −5 дБ относительно −23 LUFS → 0 дБ по шкале ReplayGain (−18 LUFS)
        assertEquals(0.0, info.tags.replayGain!!.trackGainDb!!, 1e-9)
        assertArrayEquals(JPEG, info.tags.pictures.single().data)
    }

    @Test
    fun unknownOggContentIsNotAudio() {
        val file = TestFiles.oggPages(1, listOf(bin { bytes(0x80).ascii("theora").zeros(40) }, ByteArray(100)), 10)
        assertNull(TagReader().read(ByteArraySource(file), "a.ogg"))
        assertEquals(MediaKind.VIDEO, TagReader().read(ByteArraySource(file), "a.ogv")!!.kind)
    }

    // ---------- WAV / AVI ----------

    @Test
    fun readsWavInfoAndDuration() {
        val info = TestFiles.riffChunk(
            "LIST",
            bin {
                ascii("INFO")
                raw(TestFiles.riffChunk("INAM", bin { text("Дальше действовать будем мы", CP1251).bytes(0) })) // нечётная длина → выравнивание
                raw(TestFiles.riffChunk("IART", bin { text("Кино").bytes(0, 0) })) // UTF-8
                raw(TestFiles.riffChunk("IPRD", bin { ascii("Gruppa Krovi").bytes(0) }))
                raw(TestFiles.riffChunk("ICRD", bin { ascii("1988-03-01") }))
                raw(TestFiles.riffChunk("IGNR", bin { ascii("Rock") }))
                raw(TestFiles.riffChunk("ITRK", bin { ascii("4") }))
            },
        )
        val file = TestFiles.wav(listOf(TestFiles.riffChunk("junk", ByteArray(7)), info), dataBytes = 48000 * 2 * 2 * 3, sampleRate = 48000)
        val result = read(file, "a.wav")
        assertEquals(MediaFormat.WAV, result.format)
        assertEquals(3000L, result.durationMillis)
        assertEquals(48000, result.sampleRate)
        assertEquals(1536, result.bitrateKbps)
        assertEquals("Дальше действовать будем мы", result.tags.title)
        assertEquals("Кино", result.tags.artist)
        assertEquals("Gruppa Krovi", result.tags.album)
        assertEquals(1988, result.tags.year)
        assertEquals("Rock", result.tags.genre)
        assertEquals(4, result.tags.trackNumber)
    }

    @Test
    fun readsId3ChunkInsideWav() {
        val tag = id3Tag(3, 0, bin { raw(id3v23Frame("TIT2", textUtf16("Из блока id3"))) })
        val result = read(TestFiles.wav(listOf(TestFiles.riffChunk("id3 ", tag)), dataBytes = 44100 * 4))
        assertEquals("Из блока id3", result.tags.title)
        assertEquals(1000L, result.durationMillis)
    }

    @Test
    fun wavWithUnfinishedDataSizeUsesRestOfFile() {
        // запись оборвалась: в заголовке data стоит 0xFFFFFFFF
        val good = TestFiles.wav(emptyList(), dataBytes = 44100 * 4 * 2)
        val broken = good.copyOf()
        val dataAt = String(broken, Charsets.ISO_8859_1).indexOf("data")
        for (i in 0 until 4) broken[dataAt + 4 + i] = 0xFF.toByte()
        assertEquals(2000L, read(broken).durationMillis)
    }

    @Test
    fun readsAviDuration() {
        val avih = TestFiles.riffChunk("avih", bin { u32le(40_000).u32le(0).u32le(0).u32le(0).u32le(1500).zeros(36) }) // 25 кадров/с, 1500 кадров
        val body = bin { ascii("AVI ").raw(TestFiles.riffChunk("LIST", bin { ascii("hdrl").raw(avih) })).raw(TestFiles.riffChunk("LIST", bin { ascii("movi").zeros(100) })) }
        val info = read(bin { ascii("RIFF").u32le(body.size.toLong()).raw(body) }, "film.avi")
        assertEquals(MediaFormat.AVI, info.format)
        assertEquals(MediaKind.VIDEO, info.kind)
        assertEquals(60_000L, info.durationMillis)
    }

    // ---------- Matroska / TS ----------

    private fun mkv(video: Boolean, doubleDuration: Boolean, unknownSegmentSize: Boolean): ByteArray {
        val info = TestFiles.ebml(
            0x1549A966,
            bin {
                raw(TestFiles.ebml(0x2AD7B1, bin { u24be(1_000_000) }))
                if (doubleDuration) raw(TestFiles.ebml(0x4489, bin { u64be(java.lang.Double.doubleToLongBits(5_400_000.0)) }))
                else raw(TestFiles.ebml(0x4489, bin { u32be(java.lang.Float.floatToIntBits(90_500f).toLong() and 0xFFFFFFFFL) }))
                raw(TestFiles.ebml(0x7BA9, "Брат 2".toByteArray()))
            },
        )
        fun track(type: Int) = TestFiles.ebml(0xAE, bin { raw(TestFiles.ebml(0xD7, byteArrayOf(1))).raw(TestFiles.ebml(0x83, byteArrayOf(type.toByte()))) })
        val tracks = TestFiles.ebml(0x1654AE6B, bin { if (video) raw(track(1)); raw(track(2)) })
        val segmentBody = bin {
            raw(TestFiles.ebml(0x114D9B74, ByteArray(30))) // SeekHead
            raw(TestFiles.ebml(0xEC, ByteArray(200))) // Void
            raw(info).raw(tracks)
            raw(TestFiles.ebml(0x1F43B675, ByteArray(500))) // Cluster
        }
        return bin {
            raw(TestFiles.ebml(0x1A45DFA3, bin { raw(TestFiles.ebml(0x4282, "matroska".toByteArray())) }))
            raw(TestFiles.ebml(0x18538067, segmentBody, unknownSize = unknownSegmentSize))
        }
    }

    @Test
    fun readsMatroskaDurationAndKind() {
        val film = read(mkv(video = true, doubleDuration = true, unknownSegmentSize = false), "film.mkv")
        assertEquals(MediaFormat.MATROSKA, film.format)
        assertEquals(MediaKind.VIDEO, film.kind)
        assertEquals(5_400_000L, film.durationMillis)
        assertEquals("Брат 2", film.tags.title)
        val stream = read(mkv(video = true, doubleDuration = false, unknownSegmentSize = true), "x.webm")
        assertEquals(90_500L, stream.durationMillis)
        val audio = read(mkv(video = false, doubleDuration = false, unknownSegmentSize = false), "a.mka")
        assertEquals(MediaKind.AUDIO, audio.kind)
    }

    @Test
    fun recognisesTransportStream() {
        val ts = ByteArray(188 * 6)
        for (i in 0 until 6) ts[i * 188] = 0x47
        val info = read(ts, "rec.ts")
        assertEquals(MediaFormat.MPEG_TS, info.format)
        assertEquals(MediaKind.VIDEO, info.kind)
        assertNull(info.durationMillis)
        val m2ts = ByteArray(192 * 6)
        for (i in 0 until 6) m2ts[4 + i * 192] = 0x47
        assertEquals(MediaFormat.MPEG_TS, read(m2ts).format)
    }

    @Test
    fun rejectsThingsThatAreNotMedia() {
        val reader = TagReader()
        assertNull(reader.read(ByteArraySource(ByteArray(0))))
        assertNull(reader.read(ByteArraySource("Просто текстовый файл, не музыка.".toByteArray()), "notes.txt"))
        assertNull(reader.read(ByteArraySource(ByteArray(5000)), "zeros.mp3"))
        assertNull(reader.read(ByteArraySource(bin { ascii("RIFF").u32le(4).ascii("WEBP") }), "pic.webp"))
        assertNotNull(reader.read(ByteArraySource(mp3Audio(3)), "noext"))
    }

    // ---------- ADTS (AAC) ----------

    @Test
    fun adtsAacWithAndWithoutId3() {
        val pureAac = TestFiles.adtsAudio(frames = 20, sampleRateIndex = 4, channelConfig = 2)
        val info = read(pureAac, "sound.aac")
        assertEquals(MediaFormat.AAC_ADTS, info.format)
        assertEquals(MediaKind.AUDIO, info.kind)
        assertEquals(44100, info.sampleRate)
        assertEquals(2, info.channels)
        assertTrue(info.durationMillis != null && info.durationMillis!! > 0)

        // ADTS с предшествующим тегом ID3v2
        val id3 = TestFiles.id3Tag(3, 0, id3v23Frame("TIT2", textUtf8("Трек AAC")))
        val aacWithId3 = bin { raw(id3).raw(pureAac) }
        val infoWithId3 = read(aacWithId3, "tagged.aac")
        assertEquals(MediaFormat.AAC_ADTS, infoWithId3.format)
        assertEquals("Трек AAC", infoWithId3.tags.title)
        assertEquals(44100, infoWithId3.sampleRate)
    }

    // ---------- AIFF ----------

    @Test
    fun aiffWithCommAndTags() {
        val nameChunk = TestFiles.aiffTextChunk("NAME", "Song AIFF")
        val authChunk = TestFiles.aiffTextChunk("AUTH", "Musician")
        val id3Chunk = bin {
            val id3 = TestFiles.id3Tag(3, 0, id3v23Frame("TALB", textUtf8("Альбом AIFF")))
            ascii("ID3 ").u32be(id3.size.toLong()).raw(id3)
        }
        val aiffBytes = TestFiles.aiff(
            sampleRate = 48000,
            channels = 2,
            numFrames = 48000L * 30, // 30 секунд
            extraChunks = listOf(nameChunk, authChunk, id3Chunk),
        )
        val info = read(aiffBytes, "audio.aif")
        assertEquals(MediaFormat.AIFF, info.format)
        assertEquals(MediaKind.AUDIO, info.kind)
        assertEquals(48000, info.sampleRate)
        assertEquals(2, info.channels)
        assertEquals(30_000L, info.durationMillis)
        assertEquals("Song AIFF", info.tags.title)
        assertEquals("Musician", info.tags.artist)
        assertEquals("Альбом AIFF", info.tags.album)
    }

    // ---------- WMA / ASF ----------

    @Test
    fun wmaFilePropertiesAndMetadata() {
        val wmaBytes = TestFiles.wma(
            durationMs = 120_000L,
            title = "Композиция WMA",
            artist = "Группа",
            album = "Золотой диск",
            genre = "Rock",
            year = "2020",
        )
        val info = read(wmaBytes, "track.wma")
        assertEquals(MediaFormat.WMA, info.format)
        assertEquals(MediaKind.AUDIO, info.kind)
        assertEquals(120_000L, info.durationMillis)
        assertEquals("Композиция WMA", info.tags.title)
        assertEquals("Группа", info.tags.artist)
        assertEquals("Золотой диск", info.tags.album)
        assertEquals("Rock", info.tags.genre)
        assertEquals(2020, info.tags.year)
    }

    // ---------- APE (Monkey's Audio) ----------

    @Test
    fun apeHeaderAndApeV2Tags() {
        val tags = linkedMapOf(
            "Title" to "Трек APE",
            "Artist" to "Исполнитель APE",
            "Album" to "Альбом",
            "Genre" to "Acoustic",
            "Year" to "2021",
            "Track" to "4/10",
        )
        val apeBytes = TestFiles.ape(
            sampleRate = 44100,
            channels = 2,
            totalFrames = 100,
            blocksPerFrame = 4410,
            tags = tags,
        )
        val info = read(apeBytes, "song.ape")
        assertEquals(MediaFormat.APE, info.format)
        assertEquals(MediaKind.AUDIO, info.kind)
        assertEquals(44100, info.sampleRate)
        assertEquals(2, info.channels)
        assertEquals(10_000L, info.durationMillis)
        assertEquals("Трек APE", info.tags.title)
        assertEquals("Исполнитель APE", info.tags.artist)
        assertEquals("Альбом", info.tags.album)
        assertEquals("Acoustic", info.tags.genre)
        assertEquals(2021, info.tags.year)
        assertEquals(4, info.tags.trackNumber)
        assertEquals(10, info.tags.trackTotal)
    }

    // ---------- MPEG-TS duration via PCR ----------

    @Test
    fun mpegTsDurationWithPcrAndWraparound() {
        // Обычный файл: первый PCR = 90000 (1 с), последний PCR = 90000 * 61 (61 с) -> длительность 60 с
        val normalTs = TestFiles.mpegTsWithPcr(packetCount = 10, firstPcr = 90_000L, lastPcr = 90_000L * 61L)
        val normalInfo = read(normalTs, "stream.ts")
        assertEquals(MediaFormat.MPEG_TS, normalInfo.format)
        assertEquals(MediaKind.VIDEO, normalInfo.kind)
        assertEquals(60_000L, normalInfo.durationMillis)

        // Переполнение 33-битного счётчика PCR: firstPcr близко к концу (2^33 - 90000 * 10), lastPcr после переполнения (90000 * 20) -> 30 секунд
        val max33 = 1L shl 33
        val wrapFirst = max33 - 90_000L * 10L
        val wrapLast = 90_000L * 20L
        val wrapTs = TestFiles.mpegTsWithPcr(packetCount = 10, firstPcr = wrapFirst, lastPcr = wrapLast)
        val wrapInfo = read(wrapTs, "wrap.ts")
        assertEquals(30_000L, wrapInfo.durationMillis)

        // Без меток PCR: длительность null, без исключений
        val noPcrTs = ByteArray(188 * 5) { 0 }
        for (i in 0 until 5) noPcrTs[i * 188] = 0x47
        val noPcrInfo = read(noPcrTs, "nopcr.ts")
        assertNull(noPcrInfo.durationMillis)

        // Обрезанный файл
        val truncated = normalTs.copyOf(100)
        assertNull(TagReader().read(ByteArraySource(truncated), "trunc.ts")?.durationMillis)
    }
}
