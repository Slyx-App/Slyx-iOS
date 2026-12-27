// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Один файл медиатеки. */
data class Track(
    /** Полный путь — он же идентификатор. */
    val path: String,
    val folder: String,
    val fileName: String,
    val kind: MediaKind,
    val format: MediaFormat,
    val sizeBytes: Long,
    val modifiedMillis: Long,
    val durationMillis: Long? = null,
    val title: String? = null,
    val artist: String? = null,
    val album: String? = null,
    val albumArtist: String? = null,
    val genre: String? = null,
    val year: Int? = null,
    val trackNumber: Int? = null,
    val discNumber: Int? = null,
    val replayGain: ReplayGain? = null,
    val hasCover: Boolean = false,
    /** true — файл не удалось прочитать полностью (повреждён). */
    val damaged: Boolean = false,
) {
    /** Название для показа: из тега, а если его нет — имя файла без расширения. */
    val displayTitle: String get() = title ?: fileName.substringBeforeLast('.', fileName)
}

data class Album(
    val key: String,
    val title: String,
    val artist: String?,
    val year: Int?,
    /** Треки по порядку: диск, номер, название. */
    val tracks: List<Track>,
) {
    val durationMillis: Long get() = tracks.sumOf { it.durationMillis ?: 0L }
    val hasCover: Boolean get() = tracks.any { it.hasCover }
}

data class Artist(val key: String, val name: String, val albums: List<Album>, val tracks: List<Track>)

data class Genre(val key: String, val name: String, val tracks: List<Track>)

data class MediaFolder(val path: String, val name: String, val tracks: List<Track>)

/**
 * Сравнение строк для списков медиатеки:
 * - регистр не важен;
 * - «ё» — та же буква, что «е» (а не после «я», как в таблице Юникода); при прочих равных «е» раньше «ё»;
 * - числа сравниваются по величине: «Трек 2» раньше, чем «Трек 10»;
 * - кавычки, скобки и пробелы в начале не учитываются.
 */
object RussianCollator : Comparator<String> {
    override fun compare(a: String, b: String): Int {
        var i = start(a)
        var j = start(b)
        var yoTie = 0 // первое место, где строки различаются только буквами «е» и «ё»
        while (i < a.length && j < b.length) {
            val ca = a[i]
            val cb = b[j]
            if (ca in '0'..'9' && cb in '0'..'9') {
                // числовые отрезки: без ведущих нулей, более длинное число больше
                var ei = i
                while (ei < a.length && a[ei] in '0'..'9') ei++
                var ej = j
                while (ej < b.length && b[ej] in '0'..'9') ej++
                var si = i
                while (si < ei - 1 && a[si] == '0') si++
                var sj = j
                while (sj < ej - 1 && b[sj] == '0') sj++
                if (ei - si != ej - sj) return (ei - si) - (ej - sj)
                while (si < ei) {
                    if (a[si] != b[sj]) return a[si] - b[sj]
                    si++
                    sj++
                }
                i = ei
                j = ej
                continue
            }
            val la = ca.lowercaseChar()
            val lb = cb.lowercaseChar()
            // «ё» считается той же буквой, что «е»; различие учитывается, только если остальное совпало
            val wa = if (la == 'ё') 'е' else la
            val wb = if (lb == 'ё') 'е' else lb
            if (wa != wb) return wa - wb
            if (yoTie == 0 && la != lb) yoTie = if (la == 'ё') 1 else -1
            i++
            j++
        }
        val rest = (a.length - i) - (b.length - j)
        if (rest != 0) return rest
        if (yoTie != 0) return yoTie
        return a.compareTo(b) // одинаковые с точностью до регистра: порядок всё равно должен быть определённым
    }

    private fun start(s: String): Int {
        var i = 0
        while (i < s.length - 1 && !s[i].isLetterOrDigit()) i++
        return i
    }

    /** Строка для поиска: нижний регистр, «ё» как «е», без пробелов по краям. */
    fun searchKey(text: String): String = text.lowercase().replace('ё', 'е').trim()
}

/**
 * Медиатека: неизменяемый снимок списка треков с готовыми группами.
 * Группы строятся при первом обращении.
 */
class MediaLibrary(tracks: List<Track>) {
    /** Все файлы, отсортированные по названию. */
    val tracks: List<Track> = tracks.sortedWith(compareBy(RussianCollator) { it.displayTitle })

    val audio: List<Track> by lazy(LazyThreadSafetyMode.NONE) { this.tracks.filter { it.kind == MediaKind.AUDIO } }

    val videos: List<Track> by lazy(LazyThreadSafetyMode.NONE) { this.tracks.filter { it.kind == MediaKind.VIDEO } }

    /** Альбомы: треки с одинаковым названием альбома и исполнителем альбома. Треки без альбома сюда не входят. */
    val albums: List<Album> by lazy(LazyThreadSafetyMode.NONE) {
        audio.filter { it.album != null }
            .groupBy { RussianCollator.searchKey(it.albumArtist ?: it.artist ?: "") + "\u0000" + RussianCollator.searchKey(it.album!!) }
            .map { (key, list) ->
                val sorted = list.sortedWith(
                    compareBy<Track> { it.discNumber ?: 1 }.thenBy { it.trackNumber ?: Int.MAX_VALUE }
                        .thenBy(RussianCollator) { it.displayTitle },
                )
                Album(key, sorted[0].album!!, sorted.firstNotNullOfOrNull { it.albumArtist ?: it.artist }, sorted.firstNotNullOfOrNull { it.year }, sorted)
            }
            .sortedWith(compareBy(RussianCollator) { it.title })
    }

    /** Исполнители (по исполнителю альбома, а если его нет — по исполнителю трека). */
    val artists: List<Artist> by lazy(LazyThreadSafetyMode.NONE) {
        val albumsByArtist = albums.groupBy { RussianCollator.searchKey(it.artist ?: "") }
        audio.filter { (it.albumArtist ?: it.artist) != null }
            .groupBy { RussianCollator.searchKey(it.albumArtist ?: it.artist!!) }
            .map { (key, list) ->
                Artist(key, list.firstNotNullOf { it.albumArtist ?: it.artist }, albumsByArtist[key].orEmpty().sortedBy { it.year ?: Int.MAX_VALUE }, list)
            }
            .sortedWith(compareBy(RussianCollator) { it.name })
    }

    val genres: List<Genre> by lazy(LazyThreadSafetyMode.NONE) {
        audio.filter { it.genre != null }
            .groupBy { RussianCollator.searchKey(it.genre!!) }
            .map { (key, list) -> Genre(key, list[0].genre!!, list) }
            .sortedWith(compareBy(RussianCollator) { it.name })
    }

    /** Папки с файлами (каждая папка — только свои файлы, без вложенных). */
    val folders: List<MediaFolder> by lazy(LazyThreadSafetyMode.NONE) {
        this.tracks.groupBy { it.folder }
            .map { (path, list) ->
                MediaFolder(path, path.trimEnd('/', '\\').substringAfterLast('/').substringAfterLast('\\').ifEmpty { path }, list.sortedWith(compareBy(RussianCollator) { it.fileName }))
            }
            .sortedWith(compareBy(RussianCollator) { it.path })
    }

    /** Треки без альбома или без исполнителя — для раздела «Неизвестно». */
    val untagged: List<Track> by lazy(LazyThreadSafetyMode.NONE) { audio.filter { it.album == null || it.artist == null } }

    private val searchIndex: List<Pair<String, Track>> by lazy(LazyThreadSafetyMode.NONE) {
        this.tracks.map { t ->
            RussianCollator.searchKey(listOfNotNull(t.title, t.artist, t.album, t.albumArtist, t.genre, t.fileName).joinToString(" ")) to t
        }
    }

    /**
     * Поиск по названию, исполнителю, альбому, жанру и имени файла. Регистр и «ё/е» не важны;
     * если слов несколько, должны найтись все. Сначала идут треки, у которых запрос встречается в названии.
     */
    fun search(query: String, limit: Int = 200): List<Track> {
        val words = RussianCollator.searchKey(query).split(' ', '\t').filter { it.isNotEmpty() }
        if (words.isEmpty()) return emptyList()
        val found = ArrayList<Track>()
        for ((text, track) in searchIndex) {
            if (words.all { text.contains(it) }) found += track
        }
        val whole = RussianCollator.searchKey(query)
        return found.sortedBy { if (RussianCollator.searchKey(it.displayTitle).contains(whole)) 0 else 1 }.take(limit)
    }
}
