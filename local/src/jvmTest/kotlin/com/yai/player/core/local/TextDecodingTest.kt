// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.charset.Charset
import java.util.Base64

class TextDecodingTest {
    private val cp1251 = Charset.forName("windows-1251")

    @Test
    fun cp1251TableMatchesThePlatformCharset() {
        val all = ByteArray(256) { it.toByte() }
        val expected = String(all, cp1251)
        val actual = TextDecoding.cp1251(all)
        for (i in 0 until 256) {
            if (i == 0x98) continue // единственная неопределённая позиция в windows-1251
            assertEquals("byte 0x%02X".format(i), expected[i], actual[i])
        }
    }

    @Test
    fun latin1AndUtf16() {
        assertEquals("Café Ünïted", TextDecoding.latin1("Café Ünïted".toByteArray(Charsets.ISO_8859_1)))
        assertEquals("Привет", TextDecoding.utf16(byteArrayOf(0xFF.toByte(), 0xFE.toByte()) + "Привет".toByteArray(Charsets.UTF_16LE)))
        assertEquals("Привет", TextDecoding.utf16(byteArrayOf(0xFE.toByte(), 0xFF.toByte()) + "Привет".toByteArray(Charsets.UTF_16BE)))
        assertEquals("Привет", TextDecoding.utf16("Привет".toByteArray(Charsets.UTF_16BE), bigEndianDefault = true))
        assertEquals("Привет", TextDecoding.utf16("Привет".toByteArray(Charsets.UTF_16LE)))
        // нечётный хвост отбрасывается, пустые данные — пустая строка
        assertEquals("A", TextDecoding.utf16(byteArrayOf(0x41, 0x00, 0x42)))
        assertEquals("", TextDecoding.utf16(ByteArray(0)))
        assertEquals("😀", TextDecoding.utf16("😀".toByteArray(Charsets.UTF_16LE)))
    }

    @Test
    fun utf8Validation() {
        val multibyte = BooleanArray(1)
        assertTrue(TextDecoding.isValidUtf8("plain".toByteArray(), hasMultibyte = multibyte))
        assertFalse(multibyte[0])
        assertTrue(TextDecoding.isValidUtf8("Привет, мир 😀 €".toByteArray(), hasMultibyte = multibyte))
        assertTrue(multibyte[0])
        assertFalse(TextDecoding.isValidUtf8("Привет".toByteArray(cp1251)))
        assertFalse(TextDecoding.isValidUtf8(byteArrayOf(0xD0.toByte()))) // обрезано посреди символа
        assertFalse(TextDecoding.isValidUtf8(byteArrayOf(0xC0.toByte(), 0x80.toByte()))) // слишком длинная запись
        assertFalse(TextDecoding.isValidUtf8(byteArrayOf(0xED.toByte(), 0xA0.toByte(), 0x80.toByte()))) // суррогат
        assertFalse(TextDecoding.isValidUtf8(byteArrayOf(0xF5.toByte(), 0x80.toByte(), 0x80.toByte(), 0x80.toByte())))
    }

    @Test
    fun legacyTextIsDetectedAutomatically() {
        fun auto(text: String, charset: Charset) = TextDecoding.legacy(text.toByteArray(charset))
        // русские теги в cp1251
        for (text in listOf("Кино", "Группа крови", "ДДТ - Live", "Ёлка", "Алла Пугачёва - Миллион алых роз", "Я", "АБВ 2001 (remix)")) {
            assertEquals(text, auto(text, cp1251))
        }
        // западноевропейские в Latin-1
        for (text in listOf("Café del Mar", "Queensrÿche", "Mötley Crüe - Dr. Feelgood", "naïve café", "Señorita", "Björk", "Plain ASCII")) {
            assertEquals(text, auto(text, Charsets.ISO_8859_1))
        }
        // UTF-8, записанный под видом Latin-1
        assertEquals("Кино — Группа крови", auto("Кино — Группа крови", Charsets.UTF_8))
        assertEquals("Björk", auto("Björk", Charsets.UTF_8))
        // принудительный выбор
        assertEquals("Êèíî", TextDecoding.legacy("Кино".toByteArray(cp1251), charset = LegacyCharset.LATIN1))
        assertEquals("Кино", TextDecoding.legacy("Кино".toByteArray(cp1251), charset = LegacyCharset.CP1251))
        assertEquals("", TextDecoding.legacy(ByteArray(0)))
    }

    @Test
    fun base64Decoding() {
        val data = ByteArray(1000) { (it * 7).toByte() }
        assertArrayEquals(data, TextDecoding.base64(Base64.getEncoder().encodeToString(data), 4096))
        assertArrayEquals(data, TextDecoding.base64(Base64.getMimeEncoder().encodeToString(data), 4096)) // с переводами строк
        assertArrayEquals(data, TextDecoding.base64(Base64.getUrlEncoder().withoutPadding().encodeToString(data), 4096))
        assertArrayEquals(byteArrayOf(1), TextDecoding.base64("AQ==", 16))
        assertNull(TextDecoding.base64("это не base64!", 100))
        assertNull(TextDecoding.base64(Base64.getEncoder().encodeToString(data), 10)) // больше предела
    }

    @Test
    fun genreReferences() {
        assertEquals("Rock", Id3Genres.resolve("(17)"))
        assertEquals("Rock", Id3Genres.resolve("17"))
        assertEquals("Dance Hall", Id3Genres.resolve("125"))
        assertEquals("Synth-pop", Id3Genres.resolve("(13)Synth-pop"))
        assertEquals("Disco", Id3Genres.resolve("(4)(17)"))
        assertEquals("Русский рок", Id3Genres.resolve("Русский рок"))
        assertEquals("999", Id3Genres.resolve("999"))
        assertEquals("(RX)", Id3Genres.resolve("(RX)"))
    }
}
