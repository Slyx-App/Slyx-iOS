// Copyright (C) 2026 YAi. All rights reserved.
dependencies {
    "commonMainApi"(project(":model"))
    "commonMainApi"("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.8.1")
    "commonMainApi"("org.jetbrains.kotlinx:kotlinx-serialization-json:1.6.3")
    "commonMainApi"("org.jetbrains.kotlinx:kotlinx-datetime:0.6.1")
    "commonMainApi"("io.ktor:ktor-client-core:2.3.12")
    "commonMainApi"("com.squareup.okio:okio:3.9.0")
    "jvmMainApi"("io.ktor:ktor-client-cio:2.3.12")
}

kotlin {
    sourceSets {
        // iosMain — промежуточный набор иерархии. Конфигурации iosMainApi на момент
        // разбора этого файла ещё нет, поэтому зависимость добавляется здесь.
        if (System.getProperty("os.name").orEmpty().contains("Mac", ignoreCase = true)) {
            val iosMain by getting {
                dependencies {
                    api("io.ktor:ktor-client-darwin:2.3.12")
                }
            }
        }
    }
}
