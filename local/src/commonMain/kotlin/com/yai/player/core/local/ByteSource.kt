// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local

/**
 * Источник байтов с произвольным доступом — файл, кусок памяти, сетевой ресурс.
 * Разбор форматов работает только через этот интерфейс и не знает, откуда берутся данные.
 */
interface ByteSource {
    /** Полный размер в байтах. */
    val size: Long

    /**
     * Читает до [length] байтов с позиции [position] в [target], начиная с [offset].
     * Возвращает число прочитанных байтов; 0 или меньше — данных больше нет.
     */
    fun read(position: Long, target: ByteArray, offset: Int, length: Int): Int

    fun close() {}
}

/** Источник поверх массива в памяти. */
class ByteArraySource(private val data: ByteArray) : ByteSource {
    override val size: Long get() = data.size.toLong()

    override fun read(position: Long, target: ByteArray, offset: Int, length: Int): Int {
        if (position < 0 || position >= data.size) return -1
        val n = minOf(length, data.size - position.toInt())
        data.copyInto(target, offset, position.toInt(), position.toInt() + n)
        return n
    }
}

/** Файл повреждён или обрезан. Наружу не выходит: разбор возвращает то, что успел прочитать. */
internal class TagFormatException(message: String) : Exception(message)

/** Пределы, которые защищают от битых и вредоносных файлов. */
class ReadLimits(
    /** Наибольший размер одного блока тегов, который читается в память. */
    val maxTagBytes: Int = 24 * 1024 * 1024,
    /** Обложки больше этого размера пропускаются. */
    val maxPictureBytes: Int = 12 * 1024 * 1024,
    /** Текстовое поле длиннее обрезается. */
    val maxTextBytes: Int = 256 * 1024,
    /** Наибольшее число элементов (кадров, атомов, блоков, страниц), которое просматривается в одном файле. */
    val maxItems: Int = 20_000,
    /** false — обложки не читаются в память (быстрый проход при сканировании), но их наличие отмечается. */
    val readPictures: Boolean = true,
)

/**
 * Последовательное чтение чисел и строк из [ByteSource] с небольшим буфером.
 * Любой выход за пределы данных превращается в [TagFormatException].
 */
internal class ByteReader(val source: ByteSource, bufferSize: Int = 16 * 1024) {
    val size: Long = source.size
    var position: Long = 0
        private set

    private val buffer = ByteArray(bufferSize)
    private var bufferStart = 0L
    private var bufferLength = 0

    fun remaining(): Long = size - position

    fun seek(newPosition: Long) {
        if (newPosition < 0 || newPosition > size) throw TagFormatException("Seek outside the file: $newPosition")
        position = newPosition
    }

    fun skip(count: Long) = seek(position + count)

    private fun fill(at: Long): Boolean {
        var total = 0
        // источник может отдавать данные кусками: дочитываем, пока буфер не заполнится или данные не кончатся
        while (total < buffer.size) {
            val n = source.read(at + total, buffer, total, buffer.size - total)
            if (n <= 0) break
            total += n
        }
        bufferStart = at
        bufferLength = total
        return total > 0
    }

    fun u8(): Int {
        if (position < bufferStart || position >= bufferStart + bufferLength) {
            if (position >= size || !fill(position)) throw TagFormatException("Unexpected end of file at $position")
        }
        return buffer[(position++ - bufferStart).toInt()].toInt() and 0xFF
    }

    fun u16be(): Int = (u8() shl 8) or u8()

    fun u24be(): Int = (u8() shl 16) or (u8() shl 8) or u8()

    fun u32be(): Long = (u16be().toLong() shl 16) or u16be().toLong()

    fun u64be(): Long = (u32be() shl 32) or u32be()

    fun u16le(): Int = u8() or (u8() shl 8)

    fun u32le(): Long = u16le().toLong() or (u16le().toLong() shl 16)

    fun u64le(): Long = u32le() or (u32le() shl 32)

    /** Читает ровно [count] байтов; [limit] — наибольший допустимый размер. */
    fun bytes(count: Long, limit: Int): ByteArray {
        if (count < 0 || count > limit) throw TagFormatException("Block of $count bytes exceeds the limit $limit")
        if (count > remaining()) throw TagFormatException("Block of $count bytes runs past the end of the file")
        val out = ByteArray(count.toInt())
        var done = 0
        // то, что уже лежит в буфере, берём из него
        if (position >= bufferStart && position < bufferStart + bufferLength) {
            val available = minOf(out.size, (bufferStart + bufferLength - position).toInt())
            buffer.copyInto(out, 0, (position - bufferStart).toInt(), (position - bufferStart).toInt() + available)
            done = available
        }
        while (done < out.size) {
            val n = source.read(position + done, out, done, out.size - done)
            if (n <= 0) throw TagFormatException("Unexpected end of file")
            done += n
        }
        position += out.size
        return out
    }

    /** Читает до [count] байтов — сколько есть на самом деле (источник может оказаться короче заявленного размера). */
    fun bytesAvailable(count: Int): ByteArray {
        val out = ByteArray(count)
        var done = 0
        while (done < count) {
            val n = source.read(position + done, out, done, count - done)
            if (n <= 0) break
            done += n
        }
        position += done
        return if (done == count) out else out.copyOf(done)
    }

    /** Строка из [count] байтов ASCII (для четырёхбуквенных меток). */
    fun ascii(count: Int): String {
        val chars = CharArray(count)
        for (i in 0 until count) chars[i] = u8().toChar()
        return chars.concatToString()
    }
}

/** Чтение чисел из массива в памяти. */
internal object Bytes {
    fun u8(b: ByteArray, i: Int): Int = b[i].toInt() and 0xFF

    fun u16be(b: ByteArray, i: Int): Int = (u8(b, i) shl 8) or u8(b, i + 1)

    fun u24be(b: ByteArray, i: Int): Int = (u8(b, i) shl 16) or (u8(b, i + 1) shl 8) or u8(b, i + 2)

    fun u32be(b: ByteArray, i: Int): Long = (u16be(b, i).toLong() shl 16) or u16be(b, i + 2).toLong()

    fun u16le(b: ByteArray, i: Int): Int = u8(b, i) or (u8(b, i + 1) shl 8)

    fun u32le(b: ByteArray, i: Int): Long = u16le(b, i).toLong() or (u16le(b, i + 2).toLong() shl 16)

    fun ascii(b: ByteArray, from: Int, length: Int): String {
        val chars = CharArray(length)
        for (i in 0 until length) chars[i] = (b[from + i].toInt() and 0xFF).toChar()
        return chars.concatToString()
    }

    fun startsWith(b: ByteArray, offset: Int, text: String): Boolean {
        if (offset < 0 || offset + text.length > b.size) return false
        for (i in text.indices) if ((b[offset + i].toInt() and 0xFF) != text[i].code) return false
        return true
    }
}
