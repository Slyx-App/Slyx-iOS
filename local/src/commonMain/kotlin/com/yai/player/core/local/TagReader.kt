// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/**
 * Читает теги и параметры медиафайла. Формат определяется по содержимому, расширение — только подсказка.
 *
 * Повреждённый или обрезанный файл не вызывает исключений и зависаний: возвращается то, что успели
 * прочитать, с пометкой [MediaInfo.damaged]. Размеры блоков и число элементов ограничены [limits].
 */
class TagReader(
    private val limits: ReadLimits = ReadLimits(),
    private val legacyCharset: LegacyCharset = LegacyCharset.AUTO,
) {
    /**
     * @param fileName имя файла (нужно только расширение) — подсказка, когда по содержимому формат не понять
     * @return сведения о файле или null, если это не медиафайл известного формата
     */
    fun read(source: ByteSource, fileName: String? = null): MediaInfo? {
        val out = TagBuilder(limits, legacyCharset)
        return try {
            detect(ByteReader(source), fileName, out)
        } catch (e: TagFormatException) {
            null
        } catch (e: IndexOutOfBoundsException) {
            null
        } catch (e: IllegalArgumentException) {
            null
        }
    }

    private fun detect(reader: ByteReader, fileName: String?, out: TagBuilder): MediaInfo? {
        if (reader.size < 4) return null
        val extension = fileName?.substringAfterLast('.', "")?.lowercase().orEmpty()
        val id3Length = guarded(out, 0L) { Id3.readV2(reader, 0, out) }
        val start = if (id3Length < reader.size) id3Length else 0L

        reader.seek(start)
        val head = reader.bytesAvailable(minOf(1024L, reader.size - start).toInt())
        if (head.size < 4) return null

        return when {
            Bytes.startsWith(head, 0, "fLaC") -> {
                guarded(out, Unit) { Flac.read(reader, start, out) }
                out.build(MediaFormat.FLAC, MediaKind.AUDIO)
            }
            Bytes.startsWith(head, 0, "OggS") -> {
                val format = guarded(out, null) { Ogg.read(reader, out) }
                if (format == null) {
                    if (extension == "ogv") out.build(MediaFormat.UNKNOWN, MediaKind.VIDEO) else null
                } else {
                    out.build(format, MediaKind.AUDIO)
                }
            }
            Bytes.startsWith(head, 0, "RIFF") -> {
                val format = guarded(out, null) { Riff.read(reader, out) } ?: return null
                out.build(format, if (format == MediaFormat.AVI) MediaKind.VIDEO else MediaKind.AUDIO)
            }
            head.size >= 12 && isMp4(head) -> {
                val kind = guarded(out, kindByExtension(extension)) { Mp4.read(reader, out) }
                out.build(MediaFormat.MP4, kind)
            }
            head.size >= 4 && Bytes.u32be(head, 0) == 0x1A45DFA3L -> {
                val kind = guarded(out, MediaKind.VIDEO) { Matroska.read(reader, out) } ?: return null
                out.build(MediaFormat.MATROSKA, kind)
            }
            Aiff.matches(head) -> {
                guarded(out, Unit) { Aiff.read(reader, out) }
                out.build(MediaFormat.AIFF, MediaKind.AUDIO)
            }
            Wma.matches(head) -> {
                guarded(out, Unit) { Wma.read(reader, out) }
                out.build(MediaFormat.WMA, MediaKind.AUDIO)
            }
            Ape.matches(head) -> {
                guarded(out, Unit) { Ape.read(reader, start, out) }
                out.build(MediaFormat.APE, MediaKind.AUDIO)
            }
            Adts.matches(head) -> {
                guarded(out, Unit) { Adts.read(reader, start, out) }
                out.build(MediaFormat.AAC_ADTS, MediaKind.AUDIO)
            }
            MpegTs.matches(head) -> {
                val duration = guarded(out, null) { MpegTs.readDuration(reader.source) }
                if (duration != null) out.durationMillis = duration
                out.build(MediaFormat.MPEG_TS, MediaKind.VIDEO)
            }
            else -> {
                // MP3: кадры MPEG после необязательного ID3v2; в хвосте может быть ID3v1
                val hasV1 = guarded(out, false) { Id3.readV1(reader, out) }
                val audioEnd = reader.size - if (hasV1) 128 else 0
                val isMpeg = guarded(out, false) { Mp3.probe(reader, start, audioEnd, out) }
                if (isMpeg || ((id3Length > 0 || hasV1) && (extension == "mp3" || extension.isEmpty()))) {
                    out.build(MediaFormat.MP3, MediaKind.AUDIO)
                } else {
                    null
                }
            }
        }
    }

    private fun isMp4(head: ByteArray): Boolean {
        val type = Bytes.ascii(head, 4, 4)
        return type == "ftyp" || type == "moov" || type == "mdat" || type == "free" || type == "wide" || type == "skip"
    }

    private fun kindByExtension(extension: String): MediaKind =
        if (extension in MediaExtensions.VIDEO) MediaKind.VIDEO else MediaKind.AUDIO

    /** Выполняет разбор; если файл оказался битым — помечает это и возвращает запасное значение. */
    private inline fun <T> guarded(out: TagBuilder, fallback: T, block: () -> T): T = try {
        block()
    } catch (e: TagFormatException) {
        out.damaged = true
        fallback
    } catch (e: IndexOutOfBoundsException) {
        out.damaged = true
        fallback
    }
}

/** Расширения файлов, которые сканер считает медиафайлами. */
object MediaExtensions {
    val AUDIO: Set<String> = setOf("mp3", "m4a", "m4b", "aac", "flac", "ogg", "oga", "opus", "wav", "mka", "aif", "aiff", "wma", "ape")
    val VIDEO: Set<String> = setOf("mp4", "m4v", "mov", "mkv", "webm", "avi", "ts", "m2ts", "mts", "ogv", "3gp")

    fun isMedia(fileName: String): Boolean = extension(fileName).let { it in AUDIO || it in VIDEO }

    fun extension(fileName: String): String = fileName.substringAfterLast('.', "").lowercase()
}
