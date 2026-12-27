// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

enum class MediaKind { AUDIO, VIDEO }

enum class MediaFormat { MP3, MP4, FLAC, OGG_VORBIS, OGG_OPUS, WAV, MATROSKA, AVI, MPEG_TS, AAC_ADTS, AIFF, WMA, APE, UNKNOWN }

/** Картинка из тега (обложка). */
class Picture(
    val mimeType: String,
    /** Вид картинки по ID3/FLAC: 3 — передняя обложка, 0 — прочее. */
    val type: Int,
    val description: String,
    val data: ByteArray,
) {
    val isFrontCover: Boolean get() = type == 3

    override fun toString(): String = "Picture($mimeType, type=$type, ${data.size} bytes)"
}

/**
 * Усиление ReplayGain из тегов. Значения в дБ относительно опорной громкости −18 LUFS;
 * [trackGainDb] передаётся в звуковой модуль: `normalizer.notifyTrackChange(replayGain.trackGainDb)`.
 */
data class ReplayGain(
    val trackGainDb: Double? = null,
    val trackPeak: Double? = null,
    val albumGainDb: Double? = null,
    val albumPeak: Double? = null,
) {
    val isEmpty: Boolean get() = trackGainDb == null && trackPeak == null && albumGainDb == null && albumPeak == null
}

/** Теги одного файла. Пустые строки не хранятся: нет значения — null. */
data class MediaTags(
    val title: String? = null,
    val artist: String? = null,
    val album: String? = null,
    val albumArtist: String? = null,
    val genre: String? = null,
    val year: Int? = null,
    val trackNumber: Int? = null,
    val trackTotal: Int? = null,
    val discNumber: Int? = null,
    val discTotal: Int? = null,
    val composer: String? = null,
    val comment: String? = null,
    val replayGain: ReplayGain? = null,
    /** Обложки (пусто, если чтение картинок выключено в [ReadLimits]). */
    val pictures: List<Picture> = emptyList(),
    /** В файле есть обложка, даже если её не читали в память. */
    val hasPicture: Boolean = false,
)

/** Всё, что удалось узнать о файле. */
data class MediaInfo(
    val format: MediaFormat,
    val kind: MediaKind,
    val durationMillis: Long? = null,
    val sampleRate: Int? = null,
    val channels: Int? = null,
    val bitrateKbps: Int? = null,
    val tags: MediaTags = MediaTags(),
    /** true — файл оказался повреждён или обрезан; заполнено то, что успели прочитать. */
    val damaged: Boolean = false,
)

/** Накопитель тегов: первое непустое значение поля побеждает (ID3v2 важнее ID3v1 и т.п.). */
internal class TagBuilder(val limits: ReadLimits, val legacyCharset: LegacyCharset) {
    var title: String? = null
    var artist: String? = null
    var album: String? = null
    var albumArtist: String? = null
    var genre: String? = null
    var year: Int? = null
    var trackNumber: Int? = null
    var trackTotal: Int? = null
    var discNumber: Int? = null
    var discTotal: Int? = null
    var composer: String? = null
    var comment: String? = null
    var trackGainDb: Double? = null
    var trackPeak: Double? = null
    var albumGainDb: Double? = null
    var albumPeak: Double? = null
    val pictures = ArrayList<Picture>()
    var hasPicture = false

    var durationMillis: Long? = null
    var sampleRate: Int? = null
    var channels: Int? = null
    var bitrateKbps: Int? = null
    var damaged = false

    private fun text(value: String?): String? = value?.let(TextDecoding::clean)?.takeIf { it.isNotEmpty() }

    fun title(v: String?) { if (title == null) title = text(v) }
    fun artist(v: String?) { if (artist == null) artist = text(v) }
    fun album(v: String?) { if (album == null) album = text(v) }
    fun albumArtist(v: String?) { if (albumArtist == null) albumArtist = text(v) }
    fun genre(v: String?) { if (genre == null) genre = text(v) }
    fun composer(v: String?) { if (composer == null) composer = text(v) }
    fun comment(v: String?) { if (comment == null) comment = text(v) }

    /** Год из строки вида «2019», «2019-05-01», «05.2019». */
    fun year(v: String?) {
        if (year != null || v == null) return
        var run = 0
        for (i in 0..v.length) {
            if (i < v.length && v[i] in '0'..'9') {
                run++
            } else {
                if (run == 4) {
                    val y = v.substring(i - 4, i).toInt()
                    if (y in 1000..2999) {
                        year = y
                        return
                    }
                }
                run = 0
            }
        }
    }

    /** Номер вида «3» или «3/12». */
    fun track(v: String?) {
        val (n, total) = numberPair(v)
        if (trackNumber == null) trackNumber = n
        if (trackTotal == null) trackTotal = total
    }

    fun disc(v: String?) {
        val (n, total) = numberPair(v)
        if (discNumber == null) discNumber = n
        if (discTotal == null) discTotal = total
    }

    private fun numberPair(v: String?): Pair<Int?, Int?> {
        val s = text(v) ?: return null to null
        val slash = s.indexOf('/')
        val first = (if (slash >= 0) s.substring(0, slash) else s).trim().toIntOrNull()?.takeIf { it in 1..9999 }
        val second = if (slash >= 0) s.substring(slash + 1).trim().toIntOrNull()?.takeIf { it in 1..9999 } else null
        return first to second
    }

    /** Поля ReplayGain и R128 по имени (регистр не важен). true — имя распознано. */
    fun gainField(name: String, value: String?): Boolean {
        val v = text(value) ?: return false
        when (name.uppercase()) {
            "REPLAYGAIN_TRACK_GAIN" -> if (trackGainDb == null) trackGainDb = decibels(v)
            "REPLAYGAIN_ALBUM_GAIN" -> if (albumGainDb == null) albumGainDb = decibels(v)
            "REPLAYGAIN_TRACK_PEAK" -> if (trackPeak == null) trackPeak = v.toDoubleOrNull()
            "REPLAYGAIN_ALBUM_PEAK" -> if (albumPeak == null) albumPeak = v.toDoubleOrNull()
            // Opus: целое число в 1/256 дБ относительно −23 LUFS; приводим к шкале ReplayGain (−18 LUFS)
            "R128_TRACK_GAIN" -> if (trackGainDb == null) trackGainDb = v.toIntOrNull()?.let { it / 256.0 + 5.0 }
            "R128_ALBUM_GAIN" -> if (albumGainDb == null) albumGainDb = v.toIntOrNull()?.let { it / 256.0 + 5.0 }
            else -> return false
        }
        return true
    }

    /** «-6.54 dB», «+1.2», «−3 дБ» → число. */
    private fun decibels(v: String): Double? {
        var end = 0
        while (end < v.length && (v[end] in '0'..'9' || v[end] == '.' || v[end] == '-' || v[end] == '+' || v[end] == ',')) end++
        return v.substring(0, end).replace(',', '.').toDoubleOrNull()?.takeIf { it > -60.0 && it < 60.0 }
    }

    fun picture(mime: String, type: Int, description: String, data: ByteArray?) {
        hasPicture = true
        if (data != null && limits.readPictures && data.isNotEmpty()) pictures += Picture(pictureMime(mime, data), type, description, data)
    }

    /** MIME по содержимому, если тег его не указал или указал странно. */
    private fun pictureMime(declared: String, data: ByteArray): String {
        val d = declared.trim().lowercase()
        if (d.startsWith("image/")) return d
        return when {
            data.size > 3 && Bytes.u8(data, 0) == 0xFF && Bytes.u8(data, 1) == 0xD8 -> "image/jpeg"
            Bytes.startsWith(data, 1, "PNG") -> "image/png"
            Bytes.startsWith(data, 0, "GIF8") -> "image/gif"
            Bytes.startsWith(data, 0, "RIFF") && Bytes.startsWith(data, 8, "WEBP") -> "image/webp"
            d == "jpg" || d == "jpeg" -> "image/jpeg"
            d == "png" -> "image/png"
            else -> "image/unknown"
        }
    }

    fun build(format: MediaFormat, kind: MediaKind): MediaInfo {
        val gain = ReplayGain(trackGainDb, trackPeak, albumGainDb, albumPeak)
        // передняя обложка — первой
        val sorted = pictures.sortedBy { if (it.isFrontCover) 0 else 1 }
        return MediaInfo(
            format = format,
            kind = kind,
            durationMillis = durationMillis?.takeIf { it > 0 },
            sampleRate = sampleRate?.takeIf { it > 0 },
            channels = channels?.takeIf { it > 0 },
            bitrateKbps = bitrateKbps?.takeIf { it > 0 },
            tags = MediaTags(
                title, artist, album, albumArtist, genre, year, trackNumber, trackTotal, discNumber, discTotal,
                composer, comment, if (gain.isEmpty) null else gain, sorted, hasPicture,
            ),
            damaged = damaged,
        )
    }
}
