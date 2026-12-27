// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.common

import java.io.InputStream
import java.util.zip.GZIPInputStream

actual fun gunzip(input: ByteInput): ByteInput {
    val stream = object : InputStream() {
        override fun read(): Int = input.read()
        override fun read(b: ByteArray, off: Int, len: Int): Int = input.read(b, off, len)
        override fun close() = input.close()
    }
    val gzip = GZIPInputStream(stream, 64 * 1024)
    return object : ByteInput {
        override fun read(): Int = gzip.read()
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int = gzip.read(buffer, offset, length)
        override fun close() = gzip.close()
    }
}

/** Адаптер java.io.InputStream → ByteInput, чтобы старые тесты продолжали работать. */
fun InputStream.asByteInput(): ByteInput {
    val source = this
    return object : ByteInput {
        override fun read(): Int = source.read()
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int = source.read(buffer, offset, length)
        override fun close() = source.close()
    }
}
