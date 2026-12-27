// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.features.player

import java.util.Locale

/** Тип звуковой дорожки или субтитров. */
enum class TrackTitleKind {
    FORCED,
    FULL,
    SDH,
    DUB,
    MVO,
    DVO,
    AVO,
    ORIGINAL,
    COMMENTARY,
}

/**
 * Формирование человекочитаемых названий звуковых дорожек и субтитров плеера.
 *
 * Принцип:
 * В плейлистах и контейнерах дорожки часто названы технически («forced», «full», «Track 2», «rus»).
 * Данный модуль преобразует их в понятный зрителю формат:
 * «Язык · Тип [· Кодек/Каналы] [· Студия/Автор]» (например, «Русский · Форсированные», «Русский · Многоголосый · AC3 5.1 · Пифагор»).
 */
object TrackTitle {

    private fun words(vararg stems: String) =
        Regex("(?<!\\p{L})(?:" + stems.joinToString("|") + ")\\p{L}*(?!\\p{L})", RegexOption.IGNORE_CASE)

    private val KIND_WORDS: List<Pair<TrackTitleKind, Regex>> = listOf(
        TrackTitleKind.FORCED to words("forced", "форсир"),
        TrackTitleKind.SDH to words("sdh", "hearing", "cc", "слабослыш"),
        TrackTitleKind.FULL to words("full", "полн"),
        TrackTitleKind.COMMENTARY to words("comment", "коммент"),
        TrackTitleKind.DUB to words("dub", "дубл"),
        TrackTitleKind.MVO to words("mvo", "multivoice", "многоголос", "закадров"),
        TrackTitleKind.DVO to words("dvo", "двухголос"),
        TrackTitleKind.AVO to words("avo", "авторск"),
        TrackTitleKind.ORIGINAL to words("orig", "оригинал"),
    )

    private val LANGUAGE_WORDS: List<Pair<String, Regex>> = listOf(
        "ru" to words("rus", "рус"),
        "uk" to words("ukr", "укр"),
        "en" to words("eng", "англ"),
        "de" to words("ger", "deu", "deutsch", "немец"),
        "fr" to words("fre", "fra", "french", "français", "француз"),
        "es" to words("spa", "español", "испан"),
        "it" to words("ita", "итальян"),
    )

    private val NOISE = Regex("(?i)(?<!\\p{L})(subtitles?|subs?|audio|track|субтитр\\p{L}*|дорожк\\p{L}*|звук|stereo)(?!\\p{L})|\\d+(\\.\\d+)?|[\\[\\](){}|,._\\-/:]+")

    private val ISO3_TO_2: Map<String, String> by lazy {
        val map = HashMap<String, String>()
        for (two in Locale.getISOLanguages()) {
            runCatching { Locale.forLanguageTag(two).isO3Language }.getOrNull()?.let { map[it] = two }
        }
        map["ger"] = "de"; map["fre"] = "fr"; map["chi"] = "zh"; map["cze"] = "cs"; map["dut"] = "nl"; map["gre"] = "el"
        map
    }

    fun normalizeCode(code: String): String {
        val c = code.trim().lowercase(Locale.ROOT).substringBefore('-').substringBefore('_')
        return if (c.length == 3) ISO3_TO_2[c] ?: c else c
    }

    /** Определяет типы дорожки из названия. */
    fun kinds(title: String?): List<TrackTitleKind> {
        if (title.isNullOrBlank()) return emptyList()
        return KIND_WORDS.filter { (_, re) -> re.containsMatchIn(title) }.map { it.first }
    }

    /** Извлекает код языка из названия, если контейнер не объявил язык потока. */
    fun languageCode(title: String?): String? {
        if (title.isNullOrBlank()) return null
        return LANGUAGE_WORDS.firstOrNull { (_, re) -> re.containsMatchIn(title) }?.first
    }

    /**
     * Возвращает остаток названия (название студии, переводчика и т.п.) после удаления языка и типа.
     */
    fun remainder(title: String?): String {
        if (title.isNullOrBlank()) return ""
        var rest: String = title
        (KIND_WORDS.map { it.second } + LANGUAGE_WORDS.map { it.second }).forEach { rest = it.replace(rest, " ") }
        return NOISE.replace(rest, " ").replace(Regex("\\s+"), " ").trim()
    }

    /**
     * Форматирует отображаемое название дорожки.
     *
     * @param title название из потока/плейлиста.
     * @param langCode код языка (из заголовка дорожки или тегов).
     * @param locale локаль для отображения названия языка.
     * @param kindText функция локализации [TrackTitleKind].
     * @param fallback резервная подпись («Аудио 1», «Субтитры 2»).
     * @param separator разделитель частей (« · »).
     * @param forcedFlag флаг forced из заголовков потока.
     * @param codecDesc текстовое описание кодека (например, «E-AC-3», «AAC», «FLAC»), если известно.
     * @param channelsDesc текстовое описание конфигурации каналов (например, «5.1», «Stereo»), если известно.
     */
    fun display(
        title: String?,
        langCode: String?,
        locale: Locale,
        kindText: (TrackTitleKind) -> String,
        fallback: String,
        separator: String = " · ",
        forcedFlag: Boolean = false,
        codecDesc: String? = null,
        channelsDesc: String? = null,
    ): String {
        val code = langCode?.takeIf { it.isNotBlank() && !it.equals("und", ignoreCase = true) }
            ?: languageCode(title)

        val language = code?.let { normalizeCode(it) }?.let {
            runCatching { Locale.forLanguageTag(it).getDisplayLanguage(locale) }.getOrNull()
                ?.takeIf { name -> name.isNotBlank() && !name.equals(it, ignoreCase = true) }
                ?.replaceFirstChar { c -> c.titlecase(locale) }
                ?: it.uppercase(locale)
        }

        val kinds = kinds(title).let {
            if (forcedFlag && TrackTitleKind.FORCED !in it) listOf(TrackTitleKind.FORCED) + it else it
        }

        val techParts = listOfNotNull(codecDesc?.trim()?.takeIf { it.isNotEmpty() }, channelsDesc?.trim()?.takeIf { it.isNotEmpty() })
        val techString = if (techParts.isNotEmpty()) techParts.joinToString(" ") else null

        val extra = remainder(title).takeIf { it.length >= 2 && (language == null || !it.equals(language, ignoreCase = true)) }

        val head = language ?: fallback.takeIf { kinds.isNotEmpty() || techString != null }
        val parts = listOfNotNull(head) + kinds.map(kindText) + listOfNotNull(techString) + listOfNotNull(extra)

        return parts.takeIf { it.isNotEmpty() }?.joinToString(separator)
            ?: title?.takeIf { it.isNotBlank() }
            ?: fallback
    }
}
