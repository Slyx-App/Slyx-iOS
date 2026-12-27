// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

import com.yai.player.core.local.jvm.JvmFileSystem
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

class LibraryTest {
    private fun track(
        path: String, title: String? = null, artist: String? = null, album: String? = null, albumArtist: String? = null,
        genre: String? = null, year: Int? = null, number: Int? = null, disc: Int? = null, kind: MediaKind = MediaKind.AUDIO, duration: Long? = 200_000,
    ) = Track(
        path = path, folder = path.substringBeforeLast('/'), fileName = path.substringAfterLast('/'), kind = kind, format = MediaFormat.MP3,
        sizeBytes = 1000, modifiedMillis = 1, durationMillis = duration, title = title, artist = artist, album = album,
        albumArtist = albumArtist, genre = genre, year = year, trackNumber = number, discNumber = disc,
    )

    @Test
    fun russianAlphabetOrderWithYo() {
        val words = listOf("Яблоко", "ёлка", "Ежи", "Жук", "елка", "Ель", "Ёж", "ежевика", "Апельсин", "еж")
        assertEquals(
            listOf("Апельсин", "еж", "Ёж", "ежевика", "Ежи", "елка", "ёлка", "Ель", "Жук", "Яблоко"),
            words.sortedWith(RussianCollator),
        )
        // по таблице Юникода «ё» ушла бы в самый конец — проверяем, что обычная сортировка действительно другая
        assertEquals("ёлка", words.sorted().last())
    }

    @Test
    fun caseNumbersAndPunctuationInSorting() {
        assertEquals(
            listOf("Трек 1", "трек 2", "Трек 03", "Трек 10", "Трек 100"),
            listOf("Трек 10", "Трек 100", "трек 2", "Трек 1", "Трек 03").sortedWith(RussianCollator),
        )
        assertTrue(RussianCollator.compare("Трек 2", "Трек 02") != 0)
        // латиница идёт перед кириллицей; знаки в начале не мешают
        val sorted = listOf("Любэ", "(Кино)", "[Unknown] Zed", "«Алиса»", "Band").sortedWith(RussianCollator)
        assertEquals(listOf("Band", "[Unknown] Zed", "«Алиса»", "(Кино)", "Любэ"), sorted)
        assertEquals(0, RussianCollator.compare("Кино", "Кино"))
        assertTrue(RussianCollator.compare("кино", "Кино") != 0) // одинаковые по смыслу всё равно стоят в определённом порядке
        assertTrue(RussianCollator.compare("Кино", "Кино 2") < 0)
    }

    private val library = MediaLibrary(
        listOf(
            track("/m/kino/gk/03.mp3", "Группа крови", "Кино", "Группа крови", genre = "Рок", year = 1988, number = 1),
            track("/m/kino/gk/01.mp3", "Спокойная ночь", "Кино", "Группа крови", genre = "рок", year = 1988, number = 11),
            track("/m/kino/gk/02.mp3", "Война", "КИНО", "Группа Крови", genre = "Рок", number = 4),
            track("/m/kino/45/a.mp3", "Алюминиевые огурцы", "Кино", "45", genre = "Рок", year = 1982, number = 2),
            track("/m/ddt/x.mp3", "Что такое осень", "ДДТ", "Актриса Весна", genre = "Рок", year = 1992, number = 5),
            track("/m/va/1.mp3", "Ёлочка", "Детский хор", "Сборник", albumArtist = "Разные исполнители", genre = "Детское", number = 2, disc = 2),
            track("/m/va/2.mp3", "Антошка", "Ансамбль", "Сборник", albumArtist = "Разные исполнители", genre = "Детское", number = 7, disc = 1),
            track("/m/va/3.mp3", "Облака", "Хор", "Сборник", albumArtist = "Разные исполнители", number = 1, disc = 2),
            track("/m/loose/Без тегов.mp3"),
            track("/v/Брат.mkv", kind = MediaKind.VIDEO, duration = 5_400_000),
            track("/v/Ёлки.mp4", kind = MediaKind.VIDEO),
        ),
    )

    @Test
    fun groupsTracksIntoAlbumsArtistsGenresFolders() {
        assertEquals(9, library.audio.size)
        assertEquals(listOf("Брат", "Ёлки"), library.videos.map { it.displayTitle })

        assertEquals(listOf("45", "Актриса Весна", "Группа крови", "Сборник"), library.albums.map { it.title })
        val gk = library.albums[2]
        assertEquals(listOf("Группа крови", "Война", "Спокойная ночь"), gk.tracks.map { it.title }) // по номеру трека; регистр альбома не важен
        assertEquals("Кино", gk.artist)
        assertEquals(1988, gk.year)
        assertEquals(600_000L, gk.durationMillis)
        val various = library.albums[3]
        assertEquals("Разные исполнители", various.artist)
        assertEquals(listOf("Антошка", "Облака", "Ёлочка"), various.tracks.map { it.title }) // диск 1, затем диск 2 по номерам

        assertEquals(listOf("ДДТ", "Кино", "Разные исполнители"), library.artists.map { it.name })
        val kino = library.artists[1]
        assertEquals(4, kino.tracks.size)
        assertEquals(listOf("45", "Группа крови"), kino.albums.map { it.title }) // по годам

        assertEquals(listOf("Детское", "Рок"), library.genres.map { it.name })
        assertEquals(5, library.genres[1].tracks.size)

        assertEquals(listOf("/m/ddt", "/m/kino/45", "/m/kino/gk", "/m/loose", "/m/va", "/v"), library.folders.map { it.path })
        assertEquals("gk", library.folders[2].name)
        assertEquals(listOf("01.mp3", "02.mp3", "03.mp3"), library.folders[2].tracks.map { it.fileName })
        assertEquals(listOf("Без тегов"), library.untagged.map { it.displayTitle })
    }

    @Test
    fun searchIgnoresCaseAndYo() {
        assertEquals(listOf("Ёлки", "Ёлочка"), library.search("ел").filter { it.displayTitle.startsWith("Ё") }.map { it.displayTitle })
        assertEquals(listOf("Ёлки", "Ёлочка"), library.search("ЁЛ").filter { it.displayTitle.startsWith("Ё") }.map { it.displayTitle })
        assertEquals(listOf("Ёлочка"), library.search("елоч").map { it.displayTitle })
        // название альбома и трека: сначала тот, у кого запрос в названии
        assertEquals("Группа крови", library.search("группа КРОВИ").first().title)
        assertEquals(3, library.search("группа крови").size)
        assertEquals(listOf("Что такое осень"), library.search("ддт осень").map { it.title })
        assertEquals(listOf("Без тегов"), library.search("без тегов").map { it.displayTitle })
        assertEquals(4, library.search("кино").size)
        assertEquals(2, library.search("кино", limit = 2).size)
        assertTrue(library.search("   ").isEmpty())
        assertTrue(library.search("нет такого").isEmpty())
    }

    // ---------- сканер ----------

    private class FakeFs : MediaFileSystem {
        val files = LinkedHashMap<String, Pair<ByteArray, Long>>()
        val opened = ArrayList<String>()
        val brokenDirectories = HashSet<String>()

        fun put(path: String, bytes: ByteArray, modified: Long = 1) {
            files[path] = bytes to modified
        }

        override fun list(directory: String): List<FileEntry> {
            if (directory in brokenDirectories) throw IllegalStateException("no access")
            val prefix = directory.trimEnd('/') + "/"
            val names = LinkedHashMap<String, FileEntry>()
            for ((path, value) in files) {
                if (!path.startsWith(prefix)) continue
                val rest = path.substring(prefix.length)
                val name = rest.substringBefore('/')
                names[name] = if (rest.contains('/')) FileEntry(prefix + name, name, true) else FileEntry(path, name, false, value.first.size.toLong(), value.second)
            }
            return names.values.toList()
        }

        override fun open(path: String): ByteSource {
            opened += path
            return ByteArraySource(files.getValue(path).first)
        }
    }

    private fun mp3(title: String, artist: String = "Кино", album: String = "Альбом", frames: Int = 20): ByteArray = bin {
        raw(
            TestFiles.id3Tag(
                3, 0,
                bin {
                    raw(TestFiles.id3v23Frame("TIT2", TestFiles.textUtf16(title)))
                    raw(TestFiles.id3v23Frame("TPE1", TestFiles.textUtf16(artist)))
                    raw(TestFiles.id3v23Frame("TALB", TestFiles.textUtf16(album)))
                    raw(TestFiles.id3v23Frame("TXXX", TestFiles.txxx("replaygain_track_gain", "-6.5 dB")))
                    raw(TestFiles.id3v23Frame("APIC", TestFiles.apic("image/jpeg", 3, "", TestFiles.JPEG)))
                },
            ),
        )
        raw(TestFiles.mp3Audio(frames))
    }

    private fun sampleFs() = FakeFs().apply {
        put("/music/Кино/01 Песня.mp3", mp3("Песня"))
        put("/music/Кино/02 Другая.mp3", mp3("Другая"))
        put("/music/Кино/cover.jpg", ByteArray(5000))
        put("/music/Кино/notes.txt", ByteArray(5000))
        put("/music/broken.mp3", ByteArray(4000)) // нули вместо звука
        put("/music/tiny.mp3", ByteArray(10)) // слишком маленький
        put("/music/.hidden/secret.mp3", mp3("Секрет"))
        put("/music/ringtones/.nomedia", ByteArray(0))
        put("/music/ringtones/ring.mp3", mp3("Звонок"))
        put("/video/film.ts", ByteArray(188 * 20).also { for (i in 0 until 20) it[i * 188] = 0x47 })
    }

    @Test
    fun scansFoldersAndReadsTags() {
        val fs = sampleFs()
        val progress = ArrayList<Int>()
        val result = MediaScanner(fs).scan(listOf("/music", "/video"), onProgress = { n, _ -> progress += n })
        assertEquals(
            listOf("/music/broken.mp3", "/music/Кино/01 Песня.mp3", "/music/Кино/02 Другая.mp3", "/video/film.ts"),
            result.tracks.map { it.path },
        )
        assertEquals(4, result.added)
        assertEquals(0, result.updated + result.removed + result.unchanged)
        assertFalse(result.cancelled)
        assertEquals(listOf(1, 2, 3, 4), progress)

        val song = result.tracks[1]
        assertEquals("Песня", song.title)
        assertEquals("Кино", song.artist)
        assertEquals("/music/Кино", song.folder)
        assertEquals(MediaFormat.MP3, song.format)
        assertEquals(-6.5, song.replayGain!!.trackGainDb!!, 1e-9)
        assertTrue(song.hasCover) // обложка замечена, хотя в память не читалась
        assertTrue(song.durationMillis!! > 400)

        // нераспознанный файл с медиарасширением остаётся в списке, помеченный как повреждённый
        val broken = result.tracks[0]
        assertTrue(broken.damaged)
        assertEquals(MediaFormat.UNKNOWN, broken.format)
        assertEquals("broken", broken.displayTitle)
        assertNull(broken.title)

        assertEquals(MediaKind.VIDEO, result.tracks[3].kind)
        assertEquals(MediaFormat.MPEG_TS, result.tracks[3].format)
    }

    @Test
    fun rescanReadsOnlyChangedFiles() {
        val fs = sampleFs()
        val scanner = MediaScanner(fs)
        val first = scanner.scan(listOf("/music", "/video"))
        fs.opened.clear()

        fs.put("/music/Кино/02 Другая.mp3", mp3("Другая (новая версия)"), modified = 2) // изменён
        fs.put("/music/Кино/03 Третья.mp3", mp3("Третья")) // добавлен
        fs.files.remove("/video/film.ts") // удалён
        val second = scanner.scan(listOf("/music", "/video"), previous = first.tracks)

        assertEquals(listOf("/music/Кино/02 Другая.mp3", "/music/Кино/03 Третья.mp3"), fs.opened) // остальные не открывались
        assertEquals(1, second.added)
        assertEquals(1, second.updated)
        assertEquals(1, second.removed)
        assertEquals(2, second.unchanged)
        assertEquals("Другая (новая версия)", second.tracks.first { it.fileName.startsWith("02") }.title)
        assertEquals(4, second.tracks.size)
    }

    @Test
    fun cancelledScanKeepsOldTracks() {
        val fs = sampleFs()
        val scanner = MediaScanner(fs)
        val first = scanner.scan(listOf("/music", "/video"))
        var allowed = 2
        val partial = scanner.scan(listOf("/music", "/video"), previous = first.tracks, shouldContinue = { allowed-- > 0 })
        assertTrue(partial.cancelled)
        assertEquals(0, partial.removed)
        assertEquals(first.tracks.map { it.path }.toSet(), partial.tracks.map { it.path }.toSet())
    }

    @Test
    fun unreadableFoldersLoopsAndLimitsAreHandled() {
        val fs = sampleFs()
        fs.brokenDirectories += "/music/Кино"
        val result = MediaScanner(fs).scan(listOf("/music", "/music", "/nowhere"))
        assertEquals(listOf("/music/Кино"), result.failed)
        assertEquals(listOf("/music/broken.mp3"), result.tracks.map { it.path })

        val limited = MediaScanner(sampleFs(), options = ScanOptions(maxFiles = 2)).scan(listOf("/music", "/video"))
        assertEquals(2, limited.tracks.size)
        val shallow = MediaScanner(sampleFs(), options = ScanOptions(maxDepth = 0)).scan(listOf("/music"))
        assertEquals(listOf("/music/broken.mp3"), shallow.tracks.map { it.path })
        val withHidden = MediaScanner(sampleFs(), options = ScanOptions(skipHidden = false)).scan(listOf("/music"))
        assertTrue(withHidden.tracks.any { it.title == "Секрет" })
        assertTrue(withHidden.tracks.any { it.title == "Звонок" })
    }

    @Test
    fun scansRealFilesThroughJvmAdapter() {
        val root = Files.createTempDirectory("slyx-local-test").toFile()
        try {
            // имена файлов латиницей: тест не должен зависеть от кодировки имён на сервере сборки
            File(root, "Album").mkdirs()
            File(root, "Album/01 first.mp3").writeBytes(mp3("Первая"))
            File(root, "Album/02 second.flac").writeBytes(
                bin {
                    ascii("fLaC")
                    raw(TestFiles.flacBlock(0, TestFiles.flacStreamInfo(44100, 2, 16, 44100L * 10)))
                    raw(TestFiles.flacBlock(4, TestFiles.vorbisComments("TITLE" to "Вторая", "ARTIST" to "Кино"), last = true))
                    zeros(600)
                },
            )
            File(root, "readme.txt").writeText("не музыка")
            val result = MediaScanner(JvmFileSystem()).scan(listOf(root.path))
            assertEquals(listOf("Первая", "Вторая"), result.tracks.map { it.title })
            assertEquals(10_000L, result.tracks[1].durationMillis)
            assertTrue(result.tracks[0].modifiedMillis > 0)
            assertEquals(File(root, "Album").path, result.tracks[0].folder)
            val library = MediaLibrary(result.tracks)
            assertEquals(listOf("Кино"), library.artists.map { it.name })
        } finally {
            root.deleteRecursively()
        }
    }

    // ---------- плейлисты ----------

    @Test
    fun m3u8RoundTripWithRelativePaths() {
        val entries = listOf(
            PlaylistEntry("/music/Кино/01 Песня.mp3", "Кино - Песня", 215),
            PlaylistEntry("/music/Кино/sub/02.mp3", null, null),
            PlaylistEntry("/other/03.flac", "Название, с запятой", 61),
        )
        val text = Playlists.toM3u8(entries, baseFolder = "/music")
        assertEquals(
            "#EXTM3U\n#EXTINF:215,Кино - Песня\nКино/01 Песня.mp3\nКино/sub/02.mp3\n#EXTINF:61,Название, с запятой\n/other/03.flac\n",
            text,
        )
        assertEquals(entries, Playlists.fromM3u8(text, baseFolder = "/music"))
        assertEquals(entries, Playlists.fromM3u8(Playlists.toM3u8(entries)))
    }

    @Test
    fun m3u8ImportIsTolerant() {
        val text = "\uFEFF#EXTM3U\r\n\r\n# комментарий\r\n#EXTINF:-1 tvg-id=\"x\",Без длительности\r\n../other/a.mp3\r\n#EXTINF:12.7,\r\n./b.mp3\r\nC:\\Music\\c.mp3\r\nhttp://host/stream.mp3\r\n"
        val entries = Playlists.fromM3u8(text, baseFolder = "/music/lists")
        assertEquals(
            listOf(
                PlaylistEntry("/music/other/a.mp3", "Без длительности", null),
                PlaylistEntry("/music/lists/b.mp3", null, 12),
                PlaylistEntry("C:\\Music\\c.mp3", null, null),
                PlaylistEntry("http://host/stream.mp3", null, null),
            ),
            entries,
        )
        // Windows: относительные пути со своим разделителем
        val windows = Playlists.toM3u8(listOf(PlaylistEntry("D:\\Музыка\\Кино\\a.mp3")), baseFolder = "D:\\Музыка")
        assertEquals("#EXTM3U\nКино\\a.mp3\n", windows)
        assertEquals("D:\\Музыка\\Кино\\a.mp3", Playlists.fromM3u8(windows, baseFolder = "D:\\Музыка").single().path)
        assertTrue(Playlists.fromM3u8("").isEmpty())
    }

    @Test
    fun plsRoundTripAndTolerantImport() {
        val entries = listOf(
            PlaylistEntry("/music/a.mp3", "Кино - Песня", 215),
            PlaylistEntry("/music/sub/b.ogg", null, null),
        )
        val text = Playlists.toPls(entries, baseFolder = "/music")
        assertEquals(
            "[playlist]\nFile1=a.mp3\nTitle1=Кино - Песня\nLength1=215\nFile2=sub/b.ogg\nLength2=-1\nNumberOfEntries=2\nVersion=2\n",
            text,
        )
        assertEquals(entries, Playlists.fromPls(text, baseFolder = "/music"))
        // записи в произвольном порядке, с пропусками номеров и мусором
        val messy = "[playlist]\r\nTitle3=Третья\r\nfile3=/x/3.mp3\r\nмусор\r\nFile1=/x/1.mp3\r\nLENGTH1=10\r\nFile2=\r\nNumberOfEntries=99\r\n"
        assertEquals(
            listOf(PlaylistEntry("/x/1.mp3", null, 10), PlaylistEntry("/x/3.mp3", "Третья", null)),
            Playlists.fromPls(messy),
        )
    }

    @Test
    fun playlistEntryFromTrack() {
        val full = track("/m/a.mp3", "Песня", "Кино", duration = 215_400)
        assertEquals(PlaylistEntry("/m/a.mp3", "Кино - Песня", 215), Playlists.entry(full))
        assertEquals(PlaylistEntry("/m/Без тегов.mp3", "Без тегов", null), Playlists.entry(track("/m/Без тегов.mp3", duration = null)))
    }
}
