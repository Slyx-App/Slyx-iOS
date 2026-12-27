// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.m3u

import java.io.BufferedInputStream
import java.io.BufferedReader
import java.io.InputStream
import java.io.InputStreamReader
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * Читает плейлист по одной строке, не загружая файл в память.
 * Понимает BOM (UTF-8, UTF-16), окончания строк LF, CRLF и CR.
 * Каждая строка сначала читается как UTF-8; если это не UTF-8 — в запасной кодировке.
 */
internal class M3uLineReader(input: InputStream, private val fallback: Charset) {
    private val stream = if (input is BufferedInputStream) input else BufferedInputStream(input, 64 * 1024)
    private var utf16Reader: BufferedReader? = null
    private var buffer = ByteArray(1024)
    private var skipLineFeed = false
    private var eof = false
    private val utf8 = Charsets.UTF_8.newDecoder()
        .onMalformedInput(CodingErrorAction.REPORT)
        .onUnmappableCharacter(CodingErrorAction.REPORT)

    init {
        stream.mark(4)
        val b0 = stream.read()
        val b1 = stream.read()
        val b2 = stream.read()
        stream.reset()
        when {
            b0 == 0xEF && b1 == 0xBB && b2 == 0xBF -> stream.skip(3)
            b0 == 0xFF && b1 == 0xFE -> utf16Reader = BufferedReader(InputStreamReader(stream, Charsets.UTF_16))
            b0 == 0xFE && b1 == 0xFF -> utf16Reader = BufferedReader(InputStreamReader(stream, Charsets.UTF_16))
        }
    }

    /** Следующая строка без символов конца строки; null — файл закончился. */
    fun readLine(): String? {
        utf16Reader?.let { return it.readLine() }
        if (eof) return null
        var length = 0
        var sawAnything = false
        while (true) {
            val b = stream.read()
            if (b == -1) {
                eof = true
                break
            }
            if (skipLineFeed) {
                skipLineFeed = false
                if (b == '\n'.code) continue
            }
            sawAnything = true
            if (b == '\n'.code) break
            if (b == '\r'.code) {
                skipLineFeed = true
                break
            }
            if (length < MAX_LINE_BYTES) {
                if (length == buffer.size) buffer = buffer.copyOf(buffer.size * 2)
                buffer[length++] = b.toByte()
            }
        }
        if (!sawAnything && eof) return null
        return decode(length)
    }

    private fun decode(length: Int): String {
        if (length == 0) return ""
        return try {
            utf8.reset()
            utf8.decode(ByteBuffer.wrap(buffer, 0, length)).toString()
        } catch (e: CharacterCodingException) {
            String(buffer, 0, length, fallback)
        }
    }

    private companion object {
        /** Строки длиннее обрезаются: это защита от мусора и двоичных файлов. */
        const val MAX_LINE_BYTES = 1024 * 1024
    }
}
