// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Запись каталога. */
data class FileEntry(
    val path: String,
    val name: String,
    val isDirectory: Boolean,
    val sizeBytes: Long = 0,
    val modifiedMillis: Long = 0,
)

/**
 * Файловая система глазами сканера. Реализации: обычные файлы JVM (`jvm.JvmFileSystem`),
 * на Android — MediaStore или Storage Access Framework, на iOS — FileManager.
 */
interface MediaFileSystem {
    /** Содержимое папки. Если папку нельзя прочитать — пустой список или исключение (сканер его переживёт). */
    fun list(directory: String): List<FileEntry>

    /** Открывает файл для чтения. Сканер сам закрывает источник. */
    fun open(path: String): ByteSource
}

class ScanOptions(
    /** Наибольшая глубина вложенности папок. */
    val maxDepth: Int = 24,
    /** Наибольшее число файлов за один проход. */
    val maxFiles: Int = 200_000,
    /** Пропускать скрытые папки (имя начинается с точки) и папки с файлом .nomedia. */
    val skipHidden: Boolean = true,
    /** Файлы меньше этого размера не считаются медиа (обрывки, заглушки). */
    val minFileBytes: Long = 512,
)

class ScanResult(
    /** Все файлы медиатеки после прохода. */
    val tracks: List<Track>,
    val added: Int,
    val updated: Int,
    val removed: Int,
    val unchanged: Int,
    /** Пути файлов и папок, которые не удалось прочитать. */
    val failed: List<String>,
    /** true — проход прерван через [MediaScanner.scan] `shouldContinue`; список неполный. */
    val cancelled: Boolean,
)

/**
 * Обходит папки и собирает медиатеку.
 *
 * Повторный проход быстрый: файл, у которого не изменились размер и время изменения,
 * заново не читается — берётся из прошлого результата.
 */
class MediaScanner(
    private val fileSystem: MediaFileSystem,
    private val reader: TagReader = TagReader(ReadLimits(readPictures = false)),
    private val options: ScanOptions = ScanOptions(),
) {
    /**
     * @param roots папки для обхода
     * @param previous результат прошлого прохода (для быстрого повторного сканирования)
     * @param shouldContinue вызывается перед каждым файлом; false — остановиться
     * @param onProgress сообщает число просмотренных файлов и текущий путь
     */
    fun scan(
        roots: List<String>,
        previous: List<Track> = emptyList(),
        shouldContinue: () -> Boolean = { true },
        onProgress: (scanned: Int, path: String) -> Unit = { _, _ -> },
    ): ScanResult {
        val known = HashMap<String, Track>(previous.size * 2)
        for (t in previous) known[t.path] = t
        val result = ArrayList<Track>()
        val failed = ArrayList<String>()
        val visited = HashSet<String>()
        var added = 0
        var updated = 0
        var unchanged = 0
        var scanned = 0
        var cancelled = false

        // обход без рекурсии: стек папок с глубиной
        val stack = ArrayDeque<Pair<String, Int>>()
        for (root in roots.asReversed()) stack.addLast(root to 0)
        outer@ while (stack.isNotEmpty()) {
            val (directory, depth) = stack.removeLast()
            if (!visited.add(directory)) continue // защита от петель (ссылки, повторяющиеся корни)
            val entries = try {
                // по именам: порядок результата не зависит от того, в каком порядке отдаёт файлы система
                fileSystem.list(directory).sortedWith(compareBy(RussianCollator) { it.name })
            } catch (e: Exception) {
                failed += directory
                continue
            }
            if (options.skipHidden && entries.any { !it.isDirectory && it.name == ".nomedia" }) continue
            val directories = ArrayList<FileEntry>()
            for (entry in entries) {
                if (entry.isDirectory) {
                    if (depth < options.maxDepth && !(options.skipHidden && entry.name.startsWith("."))) directories += entry
                    continue
                }
                if (!MediaExtensions.isMedia(entry.name) || entry.sizeBytes < options.minFileBytes) continue
                if (!shouldContinue()) {
                    cancelled = true
                    break@outer
                }
                if (scanned >= options.maxFiles) break@outer
                scanned++
                onProgress(scanned, entry.path)
                val old = known[entry.path]
                if (old != null && old.sizeBytes == entry.sizeBytes && old.modifiedMillis == entry.modifiedMillis) {
                    result += old
                    unchanged++
                    continue
                }
                val track = read(entry, directory)
                if (track == null) {
                    failed += entry.path
                    continue
                }
                result += track
                if (old == null) added++ else updated++
            }
            // вложенные папки кладутся в стек в обратном порядке, чтобы обходить их по алфавиту
            for (i in directories.indices.reversed()) stack.addLast(directories[i].path to depth + 1)
        }

        val seen = HashSet<String>(result.size * 2)
        for (t in result) seen += t.path
        var removed = 0
        if (cancelled) {
            // прерванный проход ничего не удаляет: непросмотренные файлы остаются как были
            for (t in previous) if (seen.add(t.path)) result += t
        } else {
            for (t in previous) if (t.path !in seen) removed++
        }
        return ScanResult(result, added, updated, removed, unchanged, failed, cancelled)
    }

    private fun read(entry: FileEntry, directory: String): Track? {
        val info: MediaInfo? = try {
            val source = fileSystem.open(entry.path)
            try {
                reader.read(source, entry.name)
            } finally {
                source.close()
            }
        } catch (e: Exception) {
            return null
        }
        val extension = MediaExtensions.extension(entry.name)
        val tags = info?.tags ?: MediaTags()
        return Track(
            path = entry.path,
            folder = directory,
            fileName = entry.name,
            // содержимое не распознано: файл всё равно показываем — вид берём по расширению
            kind = info?.kind ?: if (extension in MediaExtensions.VIDEO) MediaKind.VIDEO else MediaKind.AUDIO,
            format = info?.format ?: MediaFormat.UNKNOWN,
            sizeBytes = entry.sizeBytes,
            modifiedMillis = entry.modifiedMillis,
            durationMillis = info?.durationMillis,
            title = tags.title,
            artist = tags.artist,
            album = tags.album,
            albumArtist = tags.albumArtist,
            genre = tags.genre,
            year = tags.year,
            trackNumber = tags.trackNumber,
            discNumber = tags.discNumber,
            replayGain = tags.replayGain,
            hasCover = tags.hasPicture,
            damaged = info == null || info.damaged,
        )
    }
}
