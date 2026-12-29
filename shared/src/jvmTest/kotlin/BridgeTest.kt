// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.shared

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.*
import org.junit.Test
import java.util.UUID

class BridgeTest {
    @Test fun toneLimitsOutputAndShapesSpeech() {
        val flat = SlyxBridge.tone("",0.0,0.0,0.0,false,"")
        assertTrue(flat.all { it == 0.0 })
        val voice = SlyxBridge.tone("",0.0,0.0,0.0,true,"")
        assertTrue(voice[7] > voice[1])
        val shaped = SlyxBridge.tone("toneBass",12.0,0.0,-2.0,false,"9,0,0")
        assertEquals(18.0,shaped[1],0.0001)
        assertTrue(shaped.drop(1).all { it + shaped[0] <= 0.0 })
    }

    @Test fun archiveUsesPlaylistTemplateAndCurrentTime() {
        val batch = SlyxBridge.readBatch("""#EXTM3U
            |#EXTINF:-1 catchup="append" catchup-days="3" catchup-source="?from={utc}&length={duration}",One
            |https://example.invalid/live/1.m3u8""".trimMargin())
        val channel = batch.channels.single()
        val rule = requireNotNull(channel.catchup)
        assertEquals(3, rule.days)
        assertEquals("stream?from=100&length=90", SlyxBridge.archive("stream", rule.type.name, rule.source.orEmpty(), 100,90,200))
        assertEquals("stream?utc=100&lutc=200", SlyxBridge.archive("stream", "SHIFT", "",100,90,200))
        assertEquals("", SlyxBridge.archive("stream","SHIFT","",300,90,200))
    }

    @Test fun guideRetainsEveryAddressAndChannel() {
        val sources = (1..4).map { "https://example.invalid/guide/$it.xml" }
        val text = buildString {
            appendLine("#EXTM3U url-tvg=\"" + sources.joinToString(",") + "\"")
            for (i in 1..96) {
                appendLine("#EXTINF:-1 tvg-id=\"$i\",Station $i")
                appendLine("https://example.invalid/live/$i.ts")
            }
        }
        val playlist = SlyxBridge.readBatch(text)
        assertEquals(sources, playlist.header.epgUrls)
        assertEquals(96, playlist.channels.size)
        val seen = mutableSetOf<String>()
        for (page in 0..3) {
            val xml = buildString {
                append("<tv>")
                for (i in page * 24 + 1..(page + 1) * 24) {
                    append("""<programme channel="$i" start="20261228090000 +0000" stop="20261228100000 +0000"><title>Event $i</title></programme>""")
                }
                append("</tv>")
            }
            Json.parseToJsonElement(SlyxBridge.xmlGuide(xml)).jsonArray.forEach {
                seen += it.jsonObject.getValue("channelId").jsonPrimitive.content
            }
        }
        assertEquals(playlist.channels.mapNotNull { it.tvgId }.toSet(), seen)
    }

    @Test fun xmlGuidePreservesTimeZoneAndEntities() {
        val raw = """<tv><programme channel="a" start="20261228090000 +0100" stop="20261228100000 +0100"><title>A &amp; B</title></programme></tv>"""
        val event = Json.parseToJsonElement(SlyxBridge.xmlGuide(raw)).jsonArray.single().jsonObject
        assertEquals("A & B", event.getValue("title").jsonPrimitive.content)
        assertEquals(3600L, event.getValue("stop").jsonPrimitive.long - event.getValue("start").jsonPrimitive.long)
        assertEquals(8L, event.getValue("start").jsonPrimitive.long / 3600 % 24)
    }

    @Test fun cataloguesAndEpisodeRequests() {
        MockWebServer().use { server ->
            val session = UUID.randomUUID().toString()
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    val url = request.requestUrl ?: return MockResponse().setResponseCode(400)
                    val action = url.queryParameter("action")
                    val payload = when (action) {
                        "get_live_streams" -> """[{"stream_id":5,"name":"Live"}]"""
                        "get_vod_streams" -> """[{"stream_id":8,"name":"Movie","container_extension":"mkv"}]"""
                        "get_series" -> """[{"series_id":4,"name":"Show"}]"""
                        "get_series_info" -> """{"episodes":{"2":[{"id":"11","season":2,"episode_num":3,"title":"Night","container_extension":"mkv"}]}}"""
                        "handshake" -> """{"js":{"token":"$session"}}"""
                        "get_profile" -> """{"js":{"id":"3","status":0}}"""
                        "get_all_channels" -> """{"js":{"data":[{"id":"9","name":"Sky","cmd":"test"}]}}"""
                        "get_epg_info" -> """{"js":{"data":{"9":[{"id":"7","name":"Day","start_timestamp":100,"stop_timestamp":200}]}}}"""
                        "get_ordered_list" -> """{"js":{"total_items":0,"max_page_items":10,"data":[]}}"""
                        "create_link" -> """{"js":{"cmd":"${server.url("/sample/" + url.queryParameter("series"))}"}}"""
                        else -> """{"js":[]}"""
                    }
                    return MockResponse().setBody(payload)
                }
            }
            server.start()
            fun config(kind: String) = buildJsonObject {
                put("id", "sample")
                put("name", "Sample")
                put("kind", kind)
                put("url", server.url("/").toString())
                put("mac", SlyxBridge.generateMac(session))
                if (kind == "xtream") {
                    put("login", UUID.randomUUID().toString())
                    put("password", UUID.randomUUID().toString())
                }
            }.toString()
            fun query(kind: String, action: String, key: String = "") = runBlocking {
                SlyxBridge.provider(config(kind), action, key, "test", 0, 0, "")
            }
            val xt = Json.parseToJsonElement(query("xtream","catalog")).jsonObject
            assertTrue(xt.getValue("channels").toString().contains("5.ts"))
            assertTrue(xt.getValue("movies").toString().contains("8.mkv"))
            assertTrue(query("xtream","series","4").contains("11.mkv"))
            val portal = Json.parseToJsonElement(query("stalker","catalog")).jsonObject
            assertTrue(portal.getValue("channels").toString().contains("Sky"))
            assertTrue(portal.getValue("guide").toString().contains("Day"))
            assertTrue(query("stalker","episode","9|3").endsWith("/sample/3"))
        }
    }
}
