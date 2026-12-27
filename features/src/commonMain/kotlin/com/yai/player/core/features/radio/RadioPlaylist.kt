// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.features.radio

/**
 * Радиостанция из пользовательского плейлиста.
 */
data class RadioStation(
    val name: String,
    val url: String,
    val group: String = DEFAULT_GROUP,
    val logoUrl: String? = null,
) {
    companion object {
        const val DEFAULT_GROUP = "Без категории"
    }
}

/**
 * Категория радиостанций (группа).
 */
data class RadioCategory(
    val name: String,
    val stations: List<RadioStation>,
)

/**
 * Изменение метаданных радиостанции между версиями плейлиста.
 */
data class RadioStationChange(
    val old: RadioStation,
    val new: RadioStation,
) {
    val isNameChanged: Boolean get() = old.name != new.name
    val isGroupChanged: Boolean get() = old.group != new.group
    val isLogoChanged: Boolean get() = old.logoUrl != new.logoUrl
}

/**
 * Результат сравнения старого и нового списков радиостанций.
 * Позволяет UI обновлять данные точечно, без мерцания и сброса фокуса.
 */
data class RadioPlaylistDiff(
    val added: List<RadioStation>,
    val removed: List<RadioStation>,
    val modified: List<RadioStationChange>,
    val unchanged: List<RadioStation>,
) {
    val hasChanges: Boolean
        get() = added.isNotEmpty() || removed.isNotEmpty() || modified.isNotEmpty()

    val totalCount: Int
        get() = added.size + modified.size + unchanged.size
}

/**
 * Результат разбора радио-плейлиста.
 */
sealed interface RadioParseResult {
    /** Успешный разбор плейлиста. */
    data class Success(
        val stations: List<RadioStation>,
        val categories: List<RadioCategory>,
    ) : RadioParseResult

    /** Ошибка при получении или разборе плейлиста. */
    sealed interface Failure : RadioParseResult {
        val message: String

        /** Сервер вернул HTML-страницу (Cloudflare, ошибка 403/404/500, страница входа провайдера). */
        data class HtmlError(
            val snippet: String,
            override val message: String = "Сервер вернул веб-страницу (HTML) вместо плейлиста: $snippet",
        ) : Failure

        /** Пустое содержимое. */
        data class EmptyContent(
            override val message: String = "Плейлист пуст",
        ) : Failure

        /** Файл не содержит записей плейлиста M3U. */
        data class NotAPlaylist(
            val preview: String,
            override val message: String = "Файл не является плейлистом M3U/M3U8",
        ) : Failure

        /** Общая ошибка парсинга. */
        data class Error(
            val cause: Throwable?,
            override val message: String,
        ) : Failure
    }
}

/**
 * Парсер M3U/M3U8 радио-плейлистов с дедупликацией, группировкой и устойчивостью к ошибкам.
 */
object RadioPlaylist {

    private val ATTRIBUTE_REGEX = Regex(
        """([a-zA-Z0-9_\-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s,]+))"""
    )

    private val HTML_START_REGEX = Regex(
        """^\s*<!DOCTYPE\s+html|^\s*<html|^\s*<head""",
        RegexOption.IGNORE_CASE
    )

    private val TITLE_TAG_REGEX = Regex(
        """<title[^>]*>(.*?)</title>""",
        RegexOption.IGNORE_CASE
    )

    /**
     * Разбирает M3U/M3U8 текстовое содержимое в список станций и категорий.
     *
     * @param content текст M3U/M3U8 плейлиста.
     * @param radioOnly если true, отбираются только записи с атрибутом radio="true" / radio="1".
     *                  Если false (по умолчанию для радио-плейлиста пользователя), берутся все валидные потоки.
     */
    fun parse(content: String, radioOnly: Boolean = false): RadioParseResult {
        val sanitized = sanitize(content)
        if (sanitized.isBlank()) {
            return RadioParseResult.Failure.EmptyContent()
        }

        // Проверка на HTML-страницу ошибки сервера
        if (isHtmlResponse(sanitized)) {
            val snippet = extractHtmlSnippet(sanitized)
            return RadioParseResult.Failure.HtmlError(snippet)
        }

        val lines = sanitized.lines()
        val stations = mutableListOf<RadioStation>()
        val seenUrls = HashSet<String>()

        var currentExtinfDuration: String? = null
        var currentAttributes = mutableMapOf<String, String>()
        var currentTitle: String? = null
        var currentExtgrp: String? = null
        var currentLogo: String? = null
        var hasPendingEntry = false

        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty()) continue

            if (line.startsWith("#EXTINF:", ignoreCase = true)) {
                // Парсим заголовок #EXTINF
                hasPendingEntry = true
                currentExtgrp = null
                currentLogo = null
                currentAttributes.clear()

                val payload = line.substring(8).trim()
                val commaIndex = findAttributeComma(payload)

                val headerPart = if (commaIndex >= 0) payload.substring(0, commaIndex) else payload
                val titlePart = if (commaIndex >= 0) payload.substring(commaIndex + 1).trim() else ""

                currentTitle = titlePart.ifBlank { null }

                // Извлекаем атрибуты
                for (match in ATTRIBUTE_REGEX.findAll(headerPart)) {
                    val key = match.groupValues[1].lowercase()
                    val value = match.groupValues[2].ifEmpty {
                        match.groupValues[3].ifEmpty {
                            match.groupValues[4]
                        }
                    }
                    currentAttributes[key] = value
                }
            } else if (line.startsWith("#EXTGRP:", ignoreCase = true)) {
                currentExtgrp = line.substring(8).trim().ifBlank { null }
            } else if (line.startsWith("#EXT-X-LOGO:", ignoreCase = true)) {
                currentLogo = line.substring(12).trim().ifBlank { null }
            } else if (line.startsWith("#EXTIMG:", ignoreCase = true)) {
                currentLogo = line.substring(8).trim().ifBlank { null }
            } else if (line.startsWith("#")) {
                // Другие комментарии и директивы (#EXTM3U, #EXTVLCOPT и т.д.) пропускаем
                continue
            } else {
                // Строка URL потока
                if (hasPendingEntry || isValidStreamUrl(line)) {
                    val url = line.trim()
                    if (isValidStreamUrl(url)) {
                        val isRadio = currentAttributes["radio"]?.let {
                            it.equals("true", ignoreCase = true) || it == "1"
                        } ?: false

                        if (!radioOnly || isRadio) {
                            val name = currentTitle
                                ?: currentAttributes["tvg-name"]
                                ?: currentAttributes["name"]
                                ?: extractNameFromUrl(url)

                            val group = currentAttributes["group-title"]
                                ?: currentExtgrp
                                ?: currentAttributes["group"]
                                ?: RadioStation.DEFAULT_GROUP

                            val logo = currentAttributes["tvg-logo"]
                                ?: currentLogo
                                ?: currentAttributes["logo"]

                            val cleanGroup = group.trim().ifBlank { RadioStation.DEFAULT_GROUP }

                            // Дедупликация по URL (сохраняем первое вхождение)
                            if (seenUrls.add(url)) {
                                stations.add(
                                    RadioStation(
                                        name = name.trim(),
                                        url = url,
                                        group = cleanGroup,
                                        logoUrl = logo?.trim()?.ifBlank { null },
                                    )
                                )
                            }
                        }
                    }

                    // Сбрасываем ожидание следующей записи
                    hasPendingEntry = false
                    currentExtinfDuration = null
                    currentAttributes.clear()
                    currentTitle = null
                    currentExtgrp = null
                    currentLogo = null
                }
            }
        }

        if (stations.isEmpty()) {
            return RadioParseResult.Failure.NotAPlaylist(
                preview = sanitized.take(200).replace("\n", " ")
            )
        }

        val categories = groupIntoCategories(stations)
        return RadioParseResult.Success(
            stations = stations,
            categories = categories,
        )
    }

    /**
     * Сравнивает старый и новый списки радиостанций.
     * Позволяет определить, какие станции добавлены, удалены или изменились.
     */
    fun diff(
        oldList: List<RadioStation>,
        newList: List<RadioStation>,
    ): RadioPlaylistDiff {
        val oldMap = oldList.associateBy { it.url }
        val newMap = newList.associateBy { it.url }

        val added = mutableListOf<RadioStation>()
        val modified = mutableListOf<RadioStationChange>()
        val unchanged = mutableListOf<RadioStation>()

        for (station in newList) {
            val oldStation = oldMap[station.url]
            if (oldStation == null) {
                added.add(station)
            } else if (oldStation == station) {
                unchanged.add(station)
            } else {
                modified.add(RadioStationChange(old = oldStation, new = station))
            }
        }

        val removed = oldList.filter { it.url !in newMap }

        return RadioPlaylistDiff(
            added = added,
            removed = removed,
            modified = modified,
            unchanged = unchanged,
        )
    }

    /**
     * Группирует список радиостанций в категории с сохранением стабильного порядка появления.
     */
    fun groupIntoCategories(stations: List<RadioStation>): List<RadioCategory> {
        val categoryOrder = LinkedHashMap<String, MutableList<RadioStation>>()

        for (station in stations) {
            val list = categoryOrder.getOrPut(station.group) { mutableListOf() }
            list.add(station)
        }

        return categoryOrder.map { (name, groupStations) ->
            RadioCategory(name = name, stations = groupStations.toList())
        }
    }

    private fun sanitize(content: String): String {
        var result = content
        if (result.startsWith("\uFEFF")) {
            result = result.substring(1)
        }
        return result.trim()
    }

    private fun isHtmlResponse(content: String): Boolean {
        if (HTML_START_REGEX.containsMatchIn(content)) {
            return true
        }
        val lower = content.take(1000).lowercase()
        return (lower.contains("<html") || lower.contains("<!doctype html")) &&
            !content.contains("#EXTINF", ignoreCase = true) &&
            !content.contains("#EXTM3U", ignoreCase = true)
    }

    private fun extractHtmlSnippet(html: String): String {
        val titleMatch = TITLE_TAG_REGEX.find(html)
        if (titleMatch != null) {
            val titleText = titleMatch.groupValues[1].trim()
            if (titleText.isNotEmpty()) {
                return titleText
            }
        }
        // Забираем первые значащие символы без тегов
        val clean = html.replace(Regex("<[^>]*>"), " ").replace(Regex("\\s+"), " ").trim()
        return if (clean.length > 120) clean.take(120) + "…" else clean.ifEmpty { "HTML Error Page" }
    }

    private fun findAttributeComma(header: String): Int {
        var inQuotes = false
        var quoteChar = ' '
        for (i in header.indices) {
            val c = header[i]
            if (!inQuotes) {
                if (c == '"' || c == '\'') {
                    inQuotes = true
                    quoteChar = c
                } else if (c == ',') {
                    return i
                }
            } else if (c == quoteChar) {
                inQuotes = false
            }
        }
        return -1
    }

    private fun isValidStreamUrl(url: String): Boolean {
        val lower = url.lowercase()
        return lower.startsWith("http://") ||
            lower.startsWith("https://") ||
            lower.startsWith("rtmp://") ||
            lower.startsWith("rtmps://") ||
            lower.startsWith("mms://") ||
            lower.startsWith("rtsp://") ||
            lower.startsWith("icecast://")
    }

    private fun extractNameFromUrl(url: String): String {
        val noQuery = url.substringBefore('?').substringBefore('#')
        val lastSegment = noQuery.substringAfterLast('/')
        val withoutExt = lastSegment.substringBeforeLast('.')
        return withoutExt.ifBlank { "Radio Station" }
    }
}
