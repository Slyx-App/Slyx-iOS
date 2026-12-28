// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.shared

import com.yai.player.core.common.ByteArrayInput
import com.yai.player.core.common.HttpEngine
import com.yai.player.core.model.*
import com.yai.player.core.xtream.XtreamClient
import com.yai.player.core.xtream.XtreamUrls
import com.yai.player.core.stalker.StalkerClient
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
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
        return encode(playlist.channels, playlist.movies, playlist.series, playlist.header.epgUrls)
    }

    private val network by lazy { HttpEngine() }

    // Only opaque identifiers cross back from the catalogue for playback.
    suspend fun provider(config: String, action: String, key: String, command: String,
                         start: Long, duration: Long, event: String): String = withContext(Dispatchers.Default) {
        try {
            val fields = kotlinx.serialization.json.Json.parseToJsonElement(config) as JsonObject
            fun field(k: String) = (fields[k] as? JsonPrimitive)?.content.orEmpty()
            val id = field("id")
            val name = field("name")
            val xt = field("kind") == "xtream"
            val client: SourceClient = if (xt) XtreamClient(
                XtreamSource(id, name, field("url"), field("login"), field("password")), network
            ) else StalkerClient(StalkerSource(id, name, field("url"), mac = field("mac"),
                login = field("login").ifBlank { null }, password = field("password").ifBlank { null },
                serialNumber = field("serial").ifBlank { null }, model = field("model").ifBlank { null }), network)
            when (action) {
                "series" -> encode(emptyList(), emptyList(), listOf(client.seriesDetails(Series(key, name))), emptyList())
                "link" -> {
                    val channel = Channel(key, name, cmd = command, catchup = Catchup(CatchupType.DEFAULT))
                    val request = if (duration > 0) StreamRequest.Archive(channel, start, duration,
                        Programme(key, name, start * 1000, (start + duration) * 1000, id = event.ifBlank { null }))
                    else StreamRequest.Live(channel)
                    client.streamLink(request).url
                }
                else -> {
                    val channels = client.channels(null)
                    val movies = if (xt) runCatching { client.movies(null) }.getOrDefault(emptyList()) else emptyList()
                    val shows = if (xt) runCatching { client.series(null) }.getOrDefault(emptyList()) else emptyList()
                    val urls = if (client is XtreamClient) listOf(XtreamUrls.xmltv(client.source)) else emptyList()
                    val guide = if (client is StalkerClient) runCatching { client.epgInfo(72).values.flatten() }
                        .getOrDefault(emptyList()) else emptyList()
                    encode(channels, movies, shows, urls, guide)
                }
            }
        } catch (cancel: kotlinx.coroutines.CancellationException) { throw cancel }
          catch (_: Exception) { "" }
    }

    private fun encode(channels: List<Channel>, movies: List<Movie>, series: List<Series>, urls: List<String>,
                       guide: List<Programme> = emptyList()): String {
        return buildJsonObject {
            put("guide", buildJsonArray {
                for (p in guide) add(buildJsonObject {
                    put("channelId", JsonPrimitive(p.channelId))
                    put("title", JsonPrimitive(p.title))
                    put("start", JsonPrimitive(p.startMillis / 1000))
                    put("stop", JsonPrimitive(p.stopMillis / 1000))
                    put("detail", JsonPrimitive(p.description.orEmpty()))
                    put("id", JsonPrimitive(p.id.orEmpty()))
                })
            })
            put("channels", buildJsonArray {
                for (ch in channels) {
                    add(buildJsonObject {
                        put("id", JsonPrimitive(ch.id))
                        put("name", JsonPrimitive(ch.name))
                        put("group", JsonPrimitive(ch.group ?: ch.categoryId ?: ""))
                        put("url", JsonPrimitive(ch.url ?: ch.cmd ?: ""))
                        put("logo", JsonPrimitive(ch.logo ?: ""))
                        put("tvgId", JsonPrimitive(ch.tvgId ?: ""))
                        put("catchup", JsonPrimitive(ch.catchup != null))
                    })
                }
            })
            put("movies", buildJsonArray {
                for (m in movies) {
                    add(buildJsonObject {
                        put("id", JsonPrimitive(m.id))
                        put("name", JsonPrimitive(m.name))
                        put("group", JsonPrimitive(m.group ?: m.categoryId ?: ""))
                        put("url", JsonPrimitive(m.url ?: ""))
                        put("plot", JsonPrimitive(m.plot.orEmpty()))
                        put("poster", JsonPrimitive(m.poster ?: ""))
                    })
                }
            })
            put("series", buildJsonArray {
                for (s in series) {
                    add(buildJsonObject {
                        put("id", JsonPrimitive(s.id))
                        put("name", JsonPrimitive(s.name))
                        put("group", JsonPrimitive(s.group ?: s.categoryId ?: ""))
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
            put("epg", JsonArray(urls.map { JsonPrimitive(it) }))
        }.toString()
    }

    fun generateMac(seed: String): String = StalkerDevice.generateMac(seed.ifBlank { "slyx" })

    fun normalizeMac(mac: String): String = StalkerDevice.normalizeMac(mac)
}
