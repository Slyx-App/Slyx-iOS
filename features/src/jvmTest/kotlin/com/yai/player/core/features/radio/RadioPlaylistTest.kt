// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.features.radio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RadioPlaylistTest {

    @Test
    fun testParseStandardRadioM3u() {
        val m3u = """
            #EXTM3U
            #EXTINF:-1 tvg-name="Record Dance" tvg-logo="https://radiorecord.ru/logo.png" group-title="Dance" radio="true",Radio Record
            https://air.radiorecord.ru:805/rr_320
            #EXTINF:-1 tvg-name="Rock FM" tvg-logo="https://rockfm.ru/logo.png" group-title="Rock",Rock FM 95.2
            http://nashe1.hostingradio.ru/rock-128.mp3
        """.trimIndent()

        val result = RadioPlaylist.parse(m3u)
        assertTrue(result is RadioParseResult.Success)

        val success = result as RadioParseResult.Success
        assertEquals(2, success.stations.size)
        assertEquals(2, success.categories.size)

        val station1 = success.stations[0]
        assertEquals("Radio Record", station1.name)
        assertEquals("https://air.radiorecord.ru:805/rr_320", station1.url)
        assertEquals("Dance", station1.group)
        assertEquals("https://radiorecord.ru/logo.png", station1.logoUrl)

        val station2 = success.stations[1]
        assertEquals("Rock FM 95.2", station2.name)
        assertEquals("http://nashe1.hostingradio.ru/rock-128.mp3", station2.url)
        assertEquals("Rock", station2.group)
        assertEquals("https://rockfm.ru/logo.png", station2.logoUrl)
    }

    @Test
    fun testParseDeduplicationByUrl() {
        val m3u = """
            #EXTM3U
            #EXTINF:-1 group-title="Pop",Pop Station One
            http://stream.example.com/radio.mp3
            #EXTINF:-1 group-title="Duplicate",Pop Station Duplicate
            http://stream.example.com/radio.mp3
            #EXTINF:-1 group-title="Rock",Rock Station
            http://stream.example.com/rock.mp3
        """.trimIndent()

        val result = RadioPlaylist.parse(m3u)
        assertTrue(result is RadioParseResult.Success)

        val success = result as RadioParseResult.Success
        assertEquals(2, success.stations.size)
        assertEquals("Pop Station One", success.stations[0].name)
        assertEquals("Rock Station", success.stations[1].name)
    }

    @Test
    fun testFallbackGroupAndName() {
        val m3u = """
            #EXTINF:-1,
            http://stream.example.com/ambient_chill.mp3
        """.trimIndent()

        val result = RadioPlaylist.parse(m3u)
        assertTrue(result is RadioParseResult.Success)

        val success = result as RadioParseResult.Success
        assertEquals(1, success.stations.size)
        val station = success.stations[0]
        assertEquals("ambient_chill", station.name)
        assertEquals(RadioStation.DEFAULT_GROUP, station.group)
        assertNull(station.logoUrl)
    }

    @Test
    fun testExtgrpAndExtLogoTags() {
        val m3u = """
            #EXTM3U
            #EXTINF:-1,Jazz Station
            #EXTGRP:Jazz & Blues
            #EXT-X-LOGO:https://jazz.example.com/logo.png
            https://jazz.example.com/stream
        """.trimIndent()

        val result = RadioPlaylist.parse(m3u)
        assertTrue(result is RadioParseResult.Success)

        val station = (result as RadioParseResult.Success).stations.first()
        assertEquals("Jazz Station", station.name)
        assertEquals("Jazz & Blues", station.group)
        assertEquals("https://jazz.example.com/logo.png", station.logoUrl)
    }

    @Test
    fun testUtf8BomHandling() {
        val m3uWithBom = "\uFEFF#EXTM3U\n#EXTINF:-1,BOM Radio\nhttp://example.com/bom.mp3"
        val result = RadioPlaylist.parse(m3uWithBom)
        assertTrue(result is RadioParseResult.Success)
        assertEquals("BOM Radio", (result as RadioParseResult.Success).stations.first().name)
    }

    @Test
    fun testRadioOnlyFilter() {
        val m3u = """
            #EXTM3U
            #EXTINF:-1 radio="true",Radio Only
            http://example.com/radio.mp3
            #EXTINF:-1,TV Stream
            http://example.com/tv.m3u8
        """.trimIndent()

        val allResult = RadioPlaylist.parse(m3u, radioOnly = false)
        assertTrue(allResult is RadioParseResult.Success)
        assertEquals(2, (allResult as RadioParseResult.Success).stations.size)

        val radioOnlyResult = RadioPlaylist.parse(m3u, radioOnly = true)
        assertTrue(radioOnlyResult is RadioParseResult.Success)
        assertEquals(1, (radioOnlyResult as RadioParseResult.Success).stations.size)
        assertEquals("Radio Only", radioOnlyResult.stations.first().name)
    }

    @Test
    fun testEmptyContentFailure() {
        val emptyResult = RadioPlaylist.parse("   \n\t  ")
        assertTrue(emptyResult is RadioParseResult.Failure.EmptyContent)
    }

    @Test
    fun testHtmlErrorDetection() {
        val htmlPage = """
            <!DOCTYPE html>
            <html lang="en">
            <head><title>502 Bad Gateway</title></head>
            <body><center><h1>502 Bad Gateway</h1></center></body>
            </html>
        """.trimIndent()

        val result = RadioPlaylist.parse(htmlPage)
        assertTrue(result is RadioParseResult.Failure.HtmlError)
        val failure = result as RadioParseResult.Failure.HtmlError
        assertTrue(failure.snippet.contains("502 Bad Gateway"))
    }

    @Test
    fun testNotAPlaylistFailure() {
        val text = "Lorem ipsum dolor sit amet, consectetur adipiscing elit."
        val result = RadioPlaylist.parse(text)
        assertTrue(result is RadioParseResult.Failure.NotAPlaylist)
    }

    @Test
    fun testCategoryGroupingPreservesOrder() {
        val stations = listOf(
            RadioStation("S1", "http://1", "Rock"),
            RadioStation("S2", "http://2", "Pop"),
            RadioStation("S3", "http://3", "Rock"),
            RadioStation("S4", "http://4", "Jazz"),
        )

        val categories = RadioPlaylist.groupIntoCategories(stations)
        assertEquals(3, categories.size)
        assertEquals("Rock", categories[0].name)
        assertEquals(2, categories[0].stations.size)
        assertEquals("Pop", categories[1].name)
        assertEquals(1, categories[1].stations.size)
        assertEquals("Jazz", categories[2].name)
        assertEquals(1, categories[2].stations.size)
    }

    @Test
    fun testDiffCalculation() {
        val stationA = RadioStation("Station A", "http://a", "Rock", "http://logoA")
        val stationB = RadioStation("Station B", "http://b", "Pop")
        val stationC = RadioStation("Station C", "http://c", "News")

        val oldList = listOf(stationA, stationB)

        // B modified (group changed to "Pop & Dance"), C added, A removed
        val stationBModified = RadioStation("Station B", "http://b", "Pop & Dance")
        val newList = listOf(stationBModified, stationC)

        val diff = RadioPlaylist.diff(oldList, newList)

        assertTrue(diff.hasChanges)
        assertEquals(1, diff.added.size)
        assertEquals("Station C", diff.added.first().name)

        assertEquals(1, diff.removed.size)
        assertEquals("Station A", diff.removed.first().name)

        assertEquals(1, diff.modified.size)
        val change = diff.modified.first()
        assertEquals("http://b", change.old.url)
        assertEquals("Pop", change.old.group)
        assertEquals("Pop & Dance", change.new.group)
        assertTrue(change.isGroupChanged)
        assertFalse(change.isNameChanged)

        assertEquals(0, diff.unchanged.size)
    }

    @Test
    fun testDiffUnchangedList() {
        val list = listOf(
            RadioStation("A", "http://a"),
            RadioStation("B", "http://b"),
        )
        val diff = RadioPlaylist.diff(list, list)
        assertFalse(diff.hasChanges)
        assertEquals(0, diff.added.size)
        assertEquals(0, diff.removed.size)
        assertEquals(0, diff.modified.size)
        assertEquals(2, diff.unchanged.size)
    }
}
