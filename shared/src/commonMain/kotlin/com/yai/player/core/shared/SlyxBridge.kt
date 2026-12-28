// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.shared

import com.yai.player.core.common.ByteArrayInput
import com.yai.player.core.m3u.M3uPlaylist
import com.yai.player.core.stalker.StalkerDevice
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject

/**
 * Мост для Swift: разбор остаётся в общем ядре, наружу уходит JSON без паролей в тексте ошибок.
 */
object SlyxBridge {
    fun parseM3u(text: String): String {
        val playlist = M3uPlaylist.read(ByteArrayInput(text.encodeToByteArray()))
        return buildJsonObject {
            put("channels", buildJsonArray {
                for (ch in playlist.channels) {
                    add(buildJsonObject {
                        put("id", JsonPrimitive(ch.id))
                        put("name", JsonPrimitive(ch.name))
                        put("group", JsonPrimitive(ch.group ?: ""))
                        put("url", JsonPrimitive(ch.url ?: ""))
                        put("logo", JsonPrimitive(ch.logo ?: ""))
                        put("tvgId", JsonPrimitive(ch.tvgId ?: ""))
                        put("catchup", JsonPrimitive(ch.catchup != null))
                    })
                }
            })
            put("movies", buildJsonArray {
                for (m in playlist.movies) {
                    add(buildJsonObject {
                        put("id", JsonPrimitive(m.id))
                        put("name", JsonPrimitive(m.name))
                        put("group", JsonPrimitive(m.group ?: ""))
                        put("url", JsonPrimitive(m.url ?: ""))
                        put("poster", JsonPrimitive(m.poster ?: ""))
                    })
                }
            })
            put("series", buildJsonArray {
                for (s in playlist.series) {
                    add(buildJsonObject {
                        put("id", JsonPrimitive(s.id))
                        put("name", JsonPrimitive(s.name))
                        put("group", JsonPrimitive(s.group ?: ""))
                        put("poster", JsonPrimitive(s.poster ?: ""))
                        put("episodes", buildJsonArray {
                            for (season in s.seasons) {
                                for (ep in season.episodes) {
                                    add(buildJsonObject {
                                        put("id", JsonPrimitive(ep.id))
                                        put("seriesId", JsonPrimitive(s.id))
                                        put("season", JsonPrimitive(season.number))
                                        put("number", JsonPrimitive(ep.number))
                                        put("title", JsonPrimitive(ep.title ?: ""))
                                        put("url", JsonPrimitive(ep.url ?: ""))
                                    })
                                }
                            }
                        })
                    })
                }
            })
            put("epg", JsonArray(playlist.header.epgUrls.map { JsonPrimitive(it) }))
            put("entries", JsonPrimitive(playlist.stats.entries))
        }.toString()
    }

    fun generateMac(seed: String): String = StalkerDevice.generateMac(seed.ifBlank { "slyx" })

    fun normalizeMac(mac: String): String = StalkerDevice.normalizeMac(mac)
}
