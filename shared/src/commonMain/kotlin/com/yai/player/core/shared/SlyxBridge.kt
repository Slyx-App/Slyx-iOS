// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.shared

import com.yai.player.core.audio.EqPresets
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
    fun readBatch(text: String): M3uPlaylist = M3uPlaylist.read(ByteArrayInput(text.encodeToByteArray()))

    fun parseM3u(text: String): String {
        val playlist = readBatch(text)
        return encode(playlist.channels, playlist.movies, playlist.series, playlist.header.epgUrls)
    }

    fun archive(live: String, kind: String, template: String, start: Long, length: Long, now: Long): String {
        if (start >= now || length <= 0) return ""
        val type = CatchupType.entries.firstOrNull { it.name == kind } ?: return ""
        return com.yai.player.core.m3u.CatchupUrlBuilder.build(live,
            Catchup(type, source = template.ifBlank { null }), start, length, now).orEmpty()
    }

    // Output is preamplification followed by VLC's ten band gains.
    fun tone(profile: String, bass: Double, mid: Double, treble: Double,
             voice: Boolean, adjustments: String): DoubleArray {
        val preset = when (profile) {
            "toneNight" -> EqPresets.NIGHT
            "toneCinema" -> EqPresets.CINEMA
            "toneBass" -> EqPresets.BASS
            "dialogue" -> EqPresets.VOCAL
            else -> EqPresets.FLAT
        }
        val speech = if (voice) EqPresets.SPEECH.gainsDb else EqPresets.FLAT.gainsDb
        val base = preset.gainsDb
        val fine = adjustments.split(',')
        val result = DoubleArray(11)
        for (i in base.indices) {
            val trim = fine.getOrNull(i)?.toDoubleOrNull()?.takeIf { it.isFinite() } ?: 0.0
            val shelf = if (i < 3) bass else if (i < 7) mid else treble
            result[i + 1] = (base[i] + speech[i] * 0.75 + shelf + trim).coerceIn(-18.0,18.0)
        }
        result[0] = minOf(preset.preampDb, -(result.maxOrNull() ?: 0.0))
        return result
    }

    fun xmlGuide(text: String): String = try {
        val guide = buildJsonArray {
            com.yai.player.core.xmltv.XmltvParser.parse(ByteArrayInput(text.encodeToByteArray())) { p ->
                add(buildJsonObject {
                    put("channelId", JsonPrimitive(p.channelId))
                    put("title", JsonPrimitive(p.title))
                    put("detail", JsonPrimitive(p.description.orEmpty()))
                    put("start", JsonPrimitive(p.startMillis / 1000))
                    put("stop", JsonPrimitive((p.stopMillis ?: (p.startMillis + 3600000)) / 1000))
                    put("id", JsonPrimitive(p.startMillis.toString()))
                })
            }
        }
        guide.toString()
    } catch (_: Exception) { "[]" }

    private val network by lazy { HttpEngine() }

    // Credentials stay in the request. Never return network error messages to the UI.
    suspend fun provider(config: String, action: String, key: String, command: String,
                         start: Long, duration: Long, event: String): String = withContext(Dispatchers.Default) {
        try {
            val fields = kotlinx.serialization.json.Json.parseToJsonElement(config) as JsonObject
            fun field(k: String) = (fields[k] as? JsonPrimitive)?.content.orEmpty()
            val id = field("id")
            val name = field("name")
            val xt = field("kind") == "xtream"
            val client: SourceClient = if (xt) XtreamClient(
                XtreamSource(id, name, field("url"), field("login"), field("password"),
                    liveFormat = if (field("liveFormat") == "m3u8") "m3u8" else "ts"), network
            ) else StalkerClient(StalkerSource(id, name, field("url"), mac = field("mac"),
                login = field("login").ifBlank { null }, password = field("password").ifBlank { null },
                deviceId = field("deviceId").ifBlank { null }, deviceId2 = field("deviceId2").ifBlank { null },
                signature = field("signature").ifBlank { null }, timezone = field("timezone").ifBlank { "UTC" },
                language = field("portalLanguage").ifBlank { "ru" },
                serialNumber = field("serial").ifBlank { null }, model = field("model").ifBlank { null }), network)
            when (action) {
                "series" -> encode(emptyList(), emptyList(), listOf(client.seriesDetails(Series(key, name))), emptyList())
                "movie" -> client.streamLink(StreamRequest.MovieStream(Movie(key, name, cmd = command))).url
                "episode" -> {
                    val ep = Episode(key, "", 1, 1, cmd = command)
                    client.streamLink(StreamRequest.EpisodeStream(ep)).url
                }
                "link" -> {
                    val channel = Channel(key, name, cmd = command, catchup = Catchup(CatchupType.DEFAULT))
                    val request = if (duration > 0) StreamRequest.Archive(channel, start, duration,
                        Programme(key, name, start * 1000, (start + duration) * 1000, id = event.ifBlank { null }))
                    else StreamRequest.Live(channel)
                    client.streamLink(request).url
                }
                else -> {
                    val channels = client.channels(null)
                    val movies = runCatching { client.movies(null) }.getOrDefault(emptyList())
                    val shows = runCatching { client.series(null) }.getOrDefault(emptyList())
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
                        put("adult", JsonPrimitive(ch.adult))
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
                        put("url", JsonPrimitive(m.url ?: m.cmd ?: ""))
                        put("plot", JsonPrimitive(listOfNotNull(m.year?.toString(), m.genre, m.plot).joinToString(" · ")))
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
                        put("plot", JsonPrimitive(listOfNotNull(s.year?.toString(), s.genre, s.plot).joinToString(" · ")))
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
                                        put("url", JsonPrimitive(ep.url ?: ep.cmd ?: ""))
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
