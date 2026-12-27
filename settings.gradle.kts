// Copyright (C) 2026 YAi. All rights reserved.
pluginManagement {
    repositories {
        gradlePluginPortal()
        mavenCentral()
    }
}
dependencyResolutionManagement {
    repositories {
        mavenCentral()
    }
}
rootProject.name = "yai-player-core"
include("model", "common", "m3u", "xtream", "stalker", "xmltv", "audio", "local", "features", "soundfx", "shared")
