// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.xmltv

import kotlin.concurrent.AtomicInt

@OptIn(kotlin.concurrent.ExperimentalStdlibApi::class)
internal actual class SyncLock {
    private val flag = AtomicInt(0)

    actual fun <T> withLock(block: () -> T): T {
        while (!flag.compareAndSet(0, 1)) {
            // короткая критическая секция хранилища телепрограммы
        }
        try {
            return block()
        } finally {
            flag.value = 0
        }
    }
}
