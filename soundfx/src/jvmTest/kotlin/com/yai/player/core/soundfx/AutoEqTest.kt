// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AutoEqTest {

    @Test
    fun testParseParametricEqText() {
        val sampleParametric = """
            # Synthetic test profile
            Preamp: -5.5 dB
            Filter 1: ON PK Fc 32.0 Hz Gain 4.8 dB Q 1.41
            Filter 2: ON LSC Fc 105.0 Hz Gain 5.2 dB Q 0.71
            Filter 3: ON HSC Fc 10000.0 Hz Gain -3.0 dB Q 0.71
            Filter 4: ON PK Fc 3200.0 Hz Gain -2.5 dB Q 2.00
            Filter 5: OFF PK Fc 6000.0 Hz Gain 0.0 dB Q 1.00
        """.trimIndent()

        val preset = AutoEqParser.parse(sampleParametric, id = "test_headphone", name = "Test Headphone Pro")
        assertEquals("test_headphone", preset.id)
        assertEquals("Test Headphone Pro", preset.name)
        assertEquals(-5.5, preset.preampDb, 0.001)

        val bands = preset.parametricBands
        assertEquals(5, bands.size)

        // Band 1: PK 32 Hz, +4.8 dB, Q 1.41, ON
        assertEquals(FxFilterType.PEAKING, bands[0].type)
        assertEquals(32.0, bands[0].frequencyHz, 0.1)
        assertEquals(4.8, bands[0].gainDb, 0.1)
        assertEquals(1.41, bands[0].q, 0.01)
        assertTrue(bands[0].enabled)

        // Band 2: LSC 105 Hz, +5.2 dB, Q 0.71, ON
        assertEquals(FxFilterType.LOW_SHELF, bands[1].type)
        assertEquals(105.0, bands[1].frequencyHz, 0.1)
        assertEquals(5.2, bands[1].gainDb, 0.1)
        assertTrue(bands[1].enabled)

        // Band 3: HSC 10000 Hz, -3.0 dB, Q 0.71, ON
        assertEquals(FxFilterType.HIGH_SHELF, bands[2].type)
        assertEquals(10000.0, bands[2].frequencyHz, 0.1)
        assertEquals(-3.0, bands[2].gainDb, 0.1)
        assertTrue(bands[2].enabled)

        // Band 5: OFF
        assertFalse(bands[4].enabled)
    }

    @Test
    fun testParseGraphicEqText() {
        val sampleGraphic = """
            GraphicEQ: 20 0.0; 25 1.5; 31.5 3.0; 62.5 4.0; 125 2.0; 250 0.0; 500 -1.0; 1000 -2.0; 2000 -1.0; 4000 1.0; 8000 2.5; 16000 -3.0; 20000 -5.0
        """.trimIndent()

        val preset = AutoEqParser.parse(sampleGraphic, id = "graphic_test", name = "Graphic Headphone")
        assertEquals("graphic_test", preset.id)
        assertEquals(0.0, preset.preampDb, 0.001)

        val g10 = preset.graphic10Gains
        assertEquals(10, g10.size)

        // Проверяем интерполяцию для опорных частот 31.25, 62.5, 1000
        assertEquals(3.0, g10[0], 0.2) // около 31.5 Гц
        assertEquals(4.0, g10[1], 0.2) // 62.5 Гц
        assertEquals(-2.0, g10[5], 0.2) // 1000 Гц
    }

    @Test
    fun testCatalogLoadingAndSearch() {
        val catalog = AutoEqCatalog()
        assertTrue(catalog.isEmpty)

        val tsvData = """
            # Synthetic headphone measurement database
            Aura Sound Studio 700	oratory1990	oratory1990/harman/Aura Sound Studio 700
            Aura Sound Studio 700 Wireless	crinacle	crinacle/harman/Aura Sound Studio 700 Wireless
            SlyX Monitor Ёлочка Pro	rtings	rtings/harman/SlyX Monitor Ёлочка Pro
            Nordic Acoustic DT-990	oratory1990	oratory1990/harman/Nordic Acoustic DT-990
        """.trimIndent()

        catalog.loadFromTsv(tsvData)
        assertEquals(4, catalog.size)

        // 1. Поиск с «е» находит запись с «ё»
        val elochkaResults = catalog.search("елочка")
        assertEquals(1, elochkaResults.size)
        assertEquals("SlyX Monitor Ёлочка Pro", elochkaResults[0].name)
        assertEquals("rtings", elochkaResults[0].source)

        // 2. Поиск по части модели с дефисом
        val dtResults = catalog.search("dt-990")
        assertEquals(1, dtResults.size)
        assertEquals("Nordic Acoustic DT-990", dtResults[0].name)

        // 3. Поиск лучшего совпадения
        val best = catalog.findBest("Aura Sound 700")
        assertNotNull(best)
        assertTrue(best!!.name.startsWith("Aura Sound Studio 700"))

        // 4. Запрос без совпадений
        val emptyResults = catalog.search("НесуществующаяМодель12345")
        assertTrue(emptyResults.isEmpty())
        assertNull(catalog.findBest("НесуществующаяМодель12345"))
    }
}
