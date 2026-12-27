// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/** Кодировка для текста, у которого она не указана или указана неверно (старые теги ID3, WAV INFO). */
enum class LegacyCharset {
    /** Определять автоматически: UTF-8, затем выбор между cp1251 и Latin-1 по виду текста. */
    AUTO,
    LATIN1,
    CP1251,
}

/** Декодирование текста тегов без java.nio: UTF-8, UTF-16, Latin-1, windows-1251. */
object TextDecoding {
    /** Символы windows-1251 для байтов 0x80–0xBF (0xC0–0xFF — это подряд буквы А…я). */
    private const val CP1251_HIGH =
        "ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏ" +
            "ђ‘’“”•–—�™љ›њќћџ" +
            " ЎўЈ¤Ґ¦§Ё©Є«¬­®Ї" +
            "°±Ііґµ¶·ё№є»јЅѕї"

    fun latin1(bytes: ByteArray, from: Int = 0, to: Int = bytes.size): String {
        val chars = CharArray(to - from)
        for (i in from until to) chars[i - from] = (bytes[i].toInt() and 0xFF).toChar()
        return chars.concatToString()
    }

    fun cp1251(bytes: ByteArray, from: Int = 0, to: Int = bytes.size): String {
        val chars = CharArray(to - from)
        for (i in from until to) {
            val b = bytes[i].toInt() and 0xFF
            chars[i - from] = when {
                b < 0x80 -> b.toChar()
                b < 0xC0 -> CP1251_HIGH[b - 0x80]
                else -> (0x0410 + (b - 0xC0)).toChar()
            }
        }
        return chars.concatToString()
    }

    fun utf8(bytes: ByteArray, from: Int = 0, to: Int = bytes.size): String = bytes.decodeToString(from, to)

    /**
     * UTF-16. Порядок байтов берётся из метки в начале (BOM); если её нет — [bigEndianDefault].
     * Нечётный последний байт отбрасывается.
     */
    fun utf16(bytes: ByteArray, from: Int = 0, to: Int = bytes.size, bigEndianDefault: Boolean = false): String {
        var start = from
        var bigEndian = bigEndianDefault
        if (to - from >= 2) {
            val b0 = bytes[from].toInt() and 0xFF
            val b1 = bytes[from + 1].toInt() and 0xFF
            if (b0 == 0xFF && b1 == 0xFE) {
                bigEndian = false
                start += 2
            } else if (b0 == 0xFE && b1 == 0xFF) {
                bigEndian = true
                start += 2
            }
        }
        val count = (to - start) / 2
        val chars = CharArray(count)
        for (i in 0 until count) {
            val a = bytes[start + i * 2].toInt() and 0xFF
            val b = bytes[start + i * 2 + 1].toInt() and 0xFF
            chars[i] = (if (bigEndian) (a shl 8) or b else (b shl 8) or a).toChar()
        }
        return chars.concatToString()
    }

    /** true, если байты — правильный UTF-8. [hasMultibyte] сообщает, были ли в нём не-ASCII символы. */
    fun isValidUtf8(bytes: ByteArray, from: Int = 0, to: Int = bytes.size, hasMultibyte: BooleanArray? = null): Boolean {
        var i = from
        var multibyte = false
        while (i < to) {
            val b = bytes[i].toInt() and 0xFF
            val extra = when {
                b < 0x80 -> 0
                b in 0xC2..0xDF -> 1
                b in 0xE0..0xEF -> 2
                b in 0xF0..0xF4 -> 3
                else -> return false
            }
            if (extra > 0 && i + extra >= to) return false // последовательность обрезана
            for (k in 1..extra) {
                val c = bytes[i + k].toInt() and 0xFF
                if (c and 0xC0 != 0x80) return false
            }
            if (extra == 2) {
                val c = bytes[i + 1].toInt() and 0xFF
                if (b == 0xE0 && c < 0xA0) return false // слишком длинная запись
                if (b == 0xED && c > 0x9F) return false // суррогаты
            } else if (extra == 3) {
                val c = bytes[i + 1].toInt() and 0xFF
                if (b == 0xF0 && c < 0x90) return false
                if (b == 0xF4 && c > 0x8F) return false
            }
            if (extra > 0) multibyte = true
            i += extra + 1
        }
        if (hasMultibyte != null && hasMultibyte.isNotEmpty()) hasMultibyte[0] = multibyte
        return true
    }

    /**
     * Текст «без кодировки»: тег говорит Latin-1, а на деле там бывает cp1251 или UTF-8.
     *
     * Порядок: чистый ASCII → как есть; правильный UTF-8 с многобайтовыми символами → UTF-8;
     * иначе выбор между cp1251 и Latin-1: в русском тексте байты 0xC0–0xFF идут подряд и их много,
     * в западноевропейском это редкие одиночные буквы с диакритикой среди латиницы.
     */
    fun legacy(bytes: ByteArray, from: Int = 0, to: Int = bytes.size, charset: LegacyCharset = LegacyCharset.AUTO): String {
        when (charset) {
            LegacyCharset.LATIN1 -> return latin1(bytes, from, to)
            LegacyCharset.CP1251 -> return cp1251(bytes, from, to)
            LegacyCharset.AUTO -> Unit
        }
        var high = 0
        var asciiLetters = 0
        var run = 0
        var longestRun = 0
        var controls = 0
        for (i in from until to) {
            val b = bytes[i].toInt() and 0xFF
            if (b >= 0xC0 || b == 0xA8 || b == 0xB8) {
                high++
                run++
                if (run > longestRun) longestRun = run
            } else {
                run = 0
                if (b >= 0x80) {
                    if (b < 0xA0) controls++
                } else if ((b >= 'a'.code && b <= 'z'.code) || (b >= 'A'.code && b <= 'Z'.code)) {
                    asciiLetters++
                }
            }
        }
        if (high == 0 && controls == 0) {
            var anyHigh = false
            for (i in from until to) if (bytes[i].toInt() and 0x80 != 0) anyHigh = true
            if (!anyHigh) return latin1(bytes, from, to)
        }
        val multibyte = BooleanArray(1)
        if (isValidUtf8(bytes, from, to, multibyte) && multibyte[0]) return utf8(bytes, from, to)
        // одиночная буква без латиницы вокруг («Я») — тоже скорее кириллица
        val looksCyrillic = longestRun >= 3 || (high >= 2 && high * 2 > asciiLetters) || asciiLetters == 0
        return if (looksCyrillic) cp1251(bytes, from, to) else latin1(bytes, from, to)
    }

    /** Убирает нулевые байты и пробелы по краям. */
    fun clean(text: String): String = text.trim { it <= ' ' || it == '﻿' }

    /** Декодирует Base64 (обычный и URL-вариант, пробелы и переводы строк пропускаются). null — если это не Base64. */
    fun base64(text: String, limit: Int): ByteArray? {
        val out = ByteArray(minOf(limit.toLong(), text.length.toLong() * 3 / 4 + 3).toInt())
        var length = 0
        var accumulator = 0
        var bits = 0
        for (c in text) {
            val value = when (c) {
                in 'A'..'Z' -> c - 'A'
                in 'a'..'z' -> c - 'a' + 26
                in '0'..'9' -> c - '0' + 52
                '+', '-' -> 62
                '/', '_' -> 63
                '=', ' ', '\n', '\r', '\t' -> continue
                else -> return null
            }
            accumulator = (accumulator shl 6) or value
            bits += 6
            if (bits >= 8) {
                bits -= 8
                if (length >= out.size) return null
                out[length++] = (accumulator shr bits).toByte()
                accumulator = accumulator and ((1 shl bits) - 1)
            }
        }
        return if (length == out.size) out else out.copyOf(length)
    }
}
