// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.common

import java.net.URLEncoder
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Base64
import java.util.Locale

object TextUtil {
    /** Кодирование значения для строки запроса (пробел — %20). */
    fun urlEncode(value: String): String = URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    /** Собирает строку запроса из пар, сохраняя порядок. */
    fun query(params: List<Pair<String, String>>): String =
        params.joinToString("&") { (k, v) -> urlEncode(k) + "=" + urlEncode(v) }

    /** Раскодирует Base64; если это не Base64 или не текст UTF-8 — возвращает исходную строку. */
    fun decodeBase64OrSelf(value: String?): String? {
        if (value.isNullOrBlank()) return value
        val compact = value.trim()
        return try {
            val bytes = Base64.getMimeDecoder().decode(compact)
            val text = String(bytes, Charsets.UTF_8)
            if (bytes.isEmpty() || text.contains('�')) value else text
        } catch (e: IllegalArgumentException) {
            value
        }
    }

    private val dateTimeFormats = listOf(
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss",
        "dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm", "dd/MM/yyyy HH:mm",
        "MMMM d, yyyy, h:mm a", "MMMM d, yyyy h:mm a", "MMM d, yyyy, h:mm a",
    ).map { DateTimeFormatter.ofPattern(it, Locale.ENGLISH) }

    private val dateFormats = listOf("yyyy-MM-dd", "dd.MM.yyyy", "dd/MM/yyyy", "MMMM d, yyyy", "MMM d, yyyy")
        .map { DateTimeFormatter.ofPattern(it, Locale.ENGLISH) }

    /**
     * Разбирает дату в распространённых у порталов форматах либо число секунд эпохи.
     * Возвращает миллисекунды эпохи или null (в том числе для 0000-00-00).
     */
    fun parseDateMillis(text: String?, zone: ZoneId = ZoneId.of("UTC")): Long? {
        val raw = text?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        if (raw.startsWith("0000")) return null
        raw.toLongOrNull()?.let { n ->
            return when {
                n <= 0 -> null
                n < 100_000_000_000L -> n * 1000
                else -> n
            }
        }
        val normalized = raw.replace(" pm", " PM").replace(" am", " AM")
        for (f in dateTimeFormats) {
            try {
                return LocalDateTime.parse(normalized, f).atZone(zone).toInstant().toEpochMilli()
            } catch (e: DateTimeParseException) {
                // пробуем следующий формат
            }
        }
        for (f in dateFormats) {
            try {
                return LocalDate.parse(normalized, f).atTime(23, 59, 59).atZone(zone).toInstant().toEpochMilli()
            } catch (e: DateTimeParseException) {
                // пробуем следующий формат
            }
        }
        return null
    }

    fun zoneOrUtc(id: String?): ZoneId = try {
        if (id.isNullOrBlank()) ZoneId.of("UTC") else ZoneId.of(id.trim())
    } catch (e: Exception) {
        ZoneId.of("UTC")
    }
}
