// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Запись плейлиста локальных файлов. */
data class PlaylistEntry(
    val path: String,
    val title: String? = null,
    /** Длительность в секундах; null — неизвестна. */
    val durationSeconds: Long? = null,
)

/** Экспорт и импорт плейлистов M3U8 и PLS. Текст в UTF-8; чтение и запись файла — на стороне приложения. */
object Playlists {
    fun entry(track: Track): PlaylistEntry {
        val title = if (track.artist != null && track.title != null) "${track.artist} - ${track.title}" else track.displayTitle
        return PlaylistEntry(track.path, title, track.durationMillis?.let { (it + 500) / 1000 })
    }

    /**
     * M3U8.
     * @param baseFolder если задана, пути внутри неё записываются относительными — плейлист можно перенести вместе с папкой
     */
    fun toM3u8(entries: List<PlaylistEntry>, baseFolder: String? = null): String {
        val out = StringBuilder("#EXTM3U\n")
        for (e in entries) {
            if (e.title != null || e.durationSeconds != null) {
                out.append("#EXTINF:").append(e.durationSeconds ?: -1).append(',').append(oneLine(e.title ?: fileName(e.path))).append('\n')
            }
            out.append(relative(e.path, baseFolder)).append('\n')
        }
        return out.toString()
    }

    /**
     * @param baseFolder папка плейлиста: относительные пути отсчитываются от неё
     */
    fun fromM3u8(text: String, baseFolder: String? = null): List<PlaylistEntry> {
        val result = ArrayList<PlaylistEntry>()
        var title: String? = null
        var duration: Long? = null
        for (raw in text.split('\n')) {
            val line = raw.trim().trim('\uFEFF')
            if (line.isEmpty()) continue
            if (line.startsWith("#EXTINF:", ignoreCase = true)) {
                val body = line.substring(8)
                val comma = body.indexOf(',')
                val head = if (comma >= 0) body.substring(0, comma) else body
                duration = head.trim().substringBefore(' ').toDoubleOrNull()?.toLong()?.takeIf { it >= 0 }
                title = if (comma >= 0) body.substring(comma + 1).trim().takeIf { it.isNotEmpty() } else null
                continue
            }
            if (line.startsWith("#")) continue
            result += PlaylistEntry(absolute(line, baseFolder), title, duration)
            title = null
            duration = null
        }
        return result
    }

    fun toPls(entries: List<PlaylistEntry>, baseFolder: String? = null): String {
        val out = StringBuilder("[playlist]\n")
        entries.forEachIndexed { index, e ->
            val n = index + 1
            out.append("File").append(n).append('=').append(relative(e.path, baseFolder)).append('\n')
            if (e.title != null) out.append("Title").append(n).append('=').append(oneLine(e.title)).append('\n')
            out.append("Length").append(n).append('=').append(e.durationSeconds ?: -1).append('\n')
        }
        out.append("NumberOfEntries=").append(entries.size).append('\n')
        out.append("Version=2\n")
        return out.toString()
    }

    fun fromPls(text: String, baseFolder: String? = null): List<PlaylistEntry> {
        val files = HashMap<Int, String>()
        val titles = HashMap<Int, String>()
        val lengths = HashMap<Int, Long>()
        for (raw in text.split('\n')) {
            val line = raw.trim().trim('\uFEFF')
            val eq = line.indexOf('=')
            if (eq <= 0) continue
            val key = line.substring(0, eq).trim().lowercase()
            val value = line.substring(eq + 1).trim()
            fun index(prefix: String): Int? = if (key.startsWith(prefix)) key.substring(prefix.length).toIntOrNull() else null
            index("file")?.let { if (value.isNotEmpty()) files[it] = value }
            index("title")?.let { if (value.isNotEmpty()) titles[it] = value }
            index("length")?.let { n -> value.toLongOrNull()?.takeIf { it >= 0 }?.let { lengths[n] = it } }
        }
        return files.keys.sorted().map { n -> PlaylistEntry(absolute(files[n]!!, baseFolder), titles[n], lengths[n]) }
    }

    private fun oneLine(text: String): String = text.replace('\n', ' ').replace('\r', ' ')

    private fun fileName(path: String): String = path.substringAfterLast('/').substringAfterLast('\\')

    private fun isAbsolute(path: String): Boolean =
        path.startsWith("/") || path.startsWith("\\") || path.contains("://") || (path.length > 2 && path[1] == ':' && (path[2] == '\\' || path[2] == '/'))

    private fun separatorOf(folder: String): Char = if (folder.contains('\\') && !folder.contains('/')) '\\' else '/'

    private fun relative(path: String, baseFolder: String?): String {
        if (baseFolder.isNullOrEmpty()) return path
        val separator = separatorOf(baseFolder)
        val prefix = if (baseFolder.endsWith(separator)) baseFolder else baseFolder + separator
        return if (path.startsWith(prefix)) path.substring(prefix.length) else path
    }

    private fun absolute(path: String, baseFolder: String?): String {
        if (baseFolder.isNullOrEmpty() || isAbsolute(path)) return path
        val separator = separatorOf(baseFolder)
        // «папка/../файл» и «./файл» приводятся к обычному виду
        val parts = ArrayList<String>()
        val leading = baseFolder.startsWith(separator)
        for (p in baseFolder.split(separator)) if (p.isNotEmpty()) parts += p
        for (p in path.split('/', '\\')) {
            when (p) {
                "", "." -> Unit
                ".." -> if (parts.isNotEmpty()) parts.removeAt(parts.size - 1)
                else -> parts += p
            }
        }
        return (if (leading) separator.toString() else "") + parts.joinToString(separator.toString())
    }
}
