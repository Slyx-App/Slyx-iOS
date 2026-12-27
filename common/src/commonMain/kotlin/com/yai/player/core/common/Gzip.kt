// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.common

/** Распаковка gzip. Реализация платформенная: на JVM — java.util.zip, на остальных — свой inflate. */
expect fun gunzip(input: ByteInput): ByteInput
