// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import kotlin.concurrent.Volatile

/**
 * Запись каталога моделей наушников AutoEQ.
 */
data class HeadphoneModel(
    val id: String,
    val name: String,
    val source: String, // e.g. "oratory1990", "crinacle", "rtings"
    val path: String    // относительный путь для загрузки профиля (например: "oratory1990/harman_over-ear_2018/Sennheiser HD 600")
) {
    val normalizedName: String = normalize(name)

    companion object {
        fun normalize(text: String): String {
            val sb = StringBuilder(text.length)
            for (ch in text.lowercase()) {
                when (ch) {
                    'ё' -> sb.append('е')
                    in 'a'..'z', in 'а'..'я', in '0'..'9' -> sb.append(ch)
                    '-', '_', ' ' -> sb.append(' ')
                    // знаки препинания и скобки игнорируем
                }
            }
            return sb.toString().replace("\\s+".toRegex(), " ").trim()
        }
    }
}

/**
 * Каталог и поисковый индекс профилей AutoEQ.
 *
 * Поддерживает быструю загрузку индекса моделей, кэширование в памяти
 * и нечувствительный к регистру поиск с поддержкой кириллицы/латиницы и «е/ё».
 */
class AutoEqCatalog {
    @Volatile
    private var entries: List<HeadphoneModel> = emptyList()

    val size: Int get() = entries.size

    val isEmpty: Boolean get() = entries.isEmpty()

    /**
     * Загружает индекс моделей из строки формата TSV (Tab-Separated Values):
     * <Название>\t<Источник>\t<Относительный путь>
     */
    fun loadFromTsv(text: String) {
        val list = mutableListOf<HeadphoneModel>()
        val lines = text.lines()
        var idCounter = 1

        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            val parts = line.split("\t")
            if (parts.size >= 3) {
                val name = parts[0].trim()
                val source = parts[1].trim()
                val path = parts[2].trim()
                val id = "eq_${idCounter++}"
                list.add(HeadphoneModel(id, name, source, path))
            } else if (parts.size == 2) {
                val name = parts[0].trim()
                val path = parts[1].trim()
                val source = path.substringBefore("/", "autoeq")
                val id = "eq_${idCounter++}"
                list.add(HeadphoneModel(id, name, source, path))
            }
        }
        entries = list
    }

    /**
     * Загружает индекс из формата CSV:
     * "Название","Источник","Путь"
     */
    fun loadFromCsv(text: String) {
        val list = mutableListOf<HeadphoneModel>()
        val lines = text.lines()
        var idCounter = 1

        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            val parts = splitCsvLine(line)
            if (parts.size >= 3) {
                val name = parts[0]
                val source = parts[1]
                val path = parts[2]
                list.add(HeadphoneModel("eq_${idCounter++}", name, source, path))
            }
        }
        entries = list
    }

    /**
     * Поиск моделей по части названия с ранжированием по релевантности.
     */
    fun search(query: String, limit: Int = 30): List<HeadphoneModel> {
        val normQuery = HeadphoneModel.normalize(query)
        if (normQuery.isEmpty()) return emptyList()

        val tokens = normQuery.split(" ").filter { it.isNotEmpty() }
        if (tokens.isEmpty()) return emptyList()

        val scored = mutableListOf<Pair<HeadphoneModel, Int>>()
        val currentEntries = entries

        for (item in currentEntries) {
            val target = item.normalizedName
            var allMatch = true
            var score = 0

            for (token in tokens) {
                val pos = target.indexOf(token)
                if (pos < 0) {
                    allMatch = false
                    break
                }
                // Бонус за начало слова или полное совпадение
                score += if (pos == 0 || target[pos - 1] == ' ') 20 else 5
            }

            if (allMatch) {
                // Бонус за точное совпадение всей строки
                if (target == normQuery) score += 100
                else if (target.startsWith(normQuery)) score += 50
                // Штраф за слишком длинные названия при коротком запросе
                score -= (target.length - normQuery.length) / 5
                scored.add(item to score)
            }
        }

        scored.sortByDescending { it.second }
        val count = minOf(scored.size, limit)
        return scored.subList(0, count).map { it.first }
    }

    /**
     * Находит наилучшее совпадение по запросу либо null.
     */
    fun findBest(query: String): HeadphoneModel? {
        return search(query, limit = 1).firstOrNull()
    }

    fun clear() {
        entries = emptyList()
    }

    private fun splitCsvLine(line: String): List<String> {
        val result = mutableListOf<String>()
        val sb = StringBuilder()
        var inQuotes = false
        var i = 0
        while (i < line.length) {
            val c = line[i]
            if (c == '"') {
                if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
                    sb.append('"')
                    i++
                } else {
                    inQuotes = !inQuotes
                }
            } else if (c == ',' && !inQuotes) {
                result.add(sb.toString().trim())
                sb.clear()
            } else {
                sb.append(c)
            }
            i++
        }
        result.add(sb.toString().trim())
        return result
    }
}
