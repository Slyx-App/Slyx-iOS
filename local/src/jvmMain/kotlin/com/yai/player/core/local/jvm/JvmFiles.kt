// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.local.jvm

import com.yai.player.core.local.ByteSource
import com.yai.player.core.local.FileEntry
import com.yai.player.core.local.MediaFileSystem
import java.io.File
import java.io.RandomAccessFile

/**
 * Адаптеры к обычным файлам JVM. Это единственное место модуля local, где используется java.*:
 * при переносе в Kotlin Multiplatform этот файл уходит в jvmMain, а для iOS пишется свой.
 */
class FileByteSource(file: File) : ByteSource {
    private val handle = RandomAccessFile(file, "r")

    override val size: Long = handle.length()

    override fun read(position: Long, target: ByteArray, offset: Int, length: Int): Int {
        if (position >= size) return -1
        handle.seek(position)
        return handle.read(target, offset, length)
    }

    override fun close() = handle.close()
}

class JvmFileSystem : MediaFileSystem {
    override fun list(directory: String): List<FileEntry> {
        val files = File(directory).listFiles() ?: return emptyList()
        return files.map { f ->
            val isDirectory = f.isDirectory
            FileEntry(f.path, f.name, isDirectory, if (isDirectory) 0 else f.length(), f.lastModified())
        }
    }

    override fun open(path: String): ByteSource = FileByteSource(File(path))
}
