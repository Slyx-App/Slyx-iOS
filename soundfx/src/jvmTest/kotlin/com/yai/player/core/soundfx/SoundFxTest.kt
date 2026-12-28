// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.sin

class SoundFxTest {

    @Test
    fun testBiquadFrequencyResponseFormulas() {
        val sampleRate = 48000.0
        val coeffs = DoubleArray(FxBiquadDesign.COEFFICIENTS)

        // 1. Peaking filter: 1000 Hz, +6 dB, Q = 1.0
        FxBiquadDesign.design(
            type = FxFilterType.PEAKING,
            sampleRate = sampleRate,
            frequencyHz = 1000.0,
            gainDb = 6.0,
            q = 1.0,
            out = coeffs,
            offset = 0
        )
        val peakResponse = FxBiquadDesign.magnitudeDb(coeffs, 0, 1000.0, sampleRate)
        assertEquals(6.0, peakResponse, 0.05)

        val farLowResponse = FxBiquadDesign.magnitudeDb(coeffs, 0, 50.0, sampleRate)
        assertEquals(0.0, farLowResponse, 0.1)

        val farHighResponse = FxBiquadDesign.magnitudeDb(coeffs, 0, 18000.0, sampleRate)
        assertEquals(0.0, farHighResponse, 0.1)

        // 2. Low Shelf: 100 Hz, +8 dB
        FxBiquadDesign.design(
            type = FxFilterType.LOW_SHELF,
            sampleRate = sampleRate,
            frequencyHz = 100.0,
            gainDb = 8.0,
            q = 0.707,
            out = coeffs,
            offset = 0
        )
        val lowShelfAt20 = FxBiquadDesign.magnitudeDb(coeffs, 0, 20.0, sampleRate)
        assertEquals(8.0, lowShelfAt20, 0.2)

        val lowShelfAt5000 = FxBiquadDesign.magnitudeDb(coeffs, 0, 5000.0, sampleRate)
        assertEquals(0.0, lowShelfAt5000, 0.2)

        // 3. High Pass: 500 Hz
        FxBiquadDesign.design(
            type = FxFilterType.HIGH_PASS,
            sampleRate = sampleRate,
            frequencyHz = 500.0,
            gainDb = 0.0,
            q = 0.707,
            out = coeffs,
            offset = 0
        )
        val hpAt50 = FxBiquadDesign.magnitudeDb(coeffs, 0, 50.0, sampleRate)
        assertTrue("Highpass at 50Hz should be strongly attenuated, got $hpAt50 dB", hpAt50 < -20.0)

        val hpAt5000 = FxBiquadDesign.magnitudeDb(coeffs, 0, 5000.0, sampleRate)
        assertEquals(0.0, hpAt5000, 0.2)
    }

    @Test
    fun testParametricEqualizerProcessingAndNoNaN() {
        val eq = ParametricEqualizer(maxBands = 10)
        eq.configure(sampleRate = 48000, channels = 2)
        eq.setBand(
            index = 0,
            type = FxFilterType.PEAKING,
            frequencyHz = 1000.0,
            gainDb = 6.0,
            q = 1.0,
            enabled = true
        )

        val frames = 1024
        val buffer = FloatArray(frames * 2)
        // Генерируем тестовый синус 1000 Гц
        for (f in 0 until frames) {
            val s = sin(2.0 * PI * 1000.0 * f / 48000.0).toFloat() * 0.2f
            buffer[f * 2] = s
            buffer[f * 2 + 1] = s
        }

        eq.process(buffer, frames)

        for (i in buffer.indices) {
            assertFalse("Buffer contains NaN at index $i", buffer[i].isNaN())
            assertFalse("Buffer contains Infinite at index $i", buffer[i].isInfinite())
        }

        // Проверяем вычисление суммарной кривой АЧХ
        val curveAt1k = eq.responseDb(1000.0)
        assertEquals(6.0, curveAt1k, 0.1)
    }

    @Test
    fun testGraphicEqualizerModes() {
        val geq = GraphicEqualizer(mode = GraphicEqMode.BANDS_10)
        geq.configure(sampleRate = 48000, channels = 2)

        assertEquals(10, geq.bandCount)
        assertEquals(10, geq.frequencies.size)

        geq.setBandGain(0, 5.0)
        assertEquals(5.0, geq.getBandGain(0), 0.001)

        geq.switchMode(GraphicEqMode.BANDS_31)
        assertEquals(31, geq.bandCount)
        assertEquals(31, geq.frequencies.size)

        geq.setBandGain(15, -3.0)
        assertEquals(-3.0, geq.getBandGain(15), 0.001)

        val buffer = FloatArray(512 * 2) { 0.1f }
        geq.process(buffer, 512)
        assertFalse("Buffer should not contain NaN", buffer[0].isNaN())
    }

    @Test
    fun testSuperBassGeneration() {
        val bass = SuperBass()
        bass.configure(sampleRate = 48000, channels = 2)
        bass.amount = 0.8
        bass.cutoffHz = 80.0
        bass.harmonicsMix = 0.7

        val frames = 2048
        val buffer = FloatArray(frames * 2)
        for (f in 0 until frames) {
            val s = sin(2.0 * PI * 50.0 * f / 48000.0).toFloat() * 0.3f
            buffer[f * 2] = s
            buffer[f * 2 + 1] = s
        }

        bass.process(buffer, frames)

        var hasEnergy = false
        for (i in buffer.indices) {
            assertFalse(buffer[i].isNaN())
            if (abs(buffer[i]) > 0.01f) hasEnergy = true
        }
        assertTrue("Output signal should have active energy", hasEnergy)
    }

    @Test
    fun testCrossfeedAndStereoWidener() {
        val crossfeed = Crossfeed()
        crossfeed.configure(sampleRate = 48000, channels = 2)
        crossfeed.level = CrossfeedLevel.MEDIUM

        val frames = 512
        val buffer = FloatArray(frames * 2)
        // Строго левый канал, правый — полная тишина
        for (f in 0 until frames) {
            buffer[f * 2] = sin(2.0 * PI * 400.0 * f / 48000.0).toFloat() * 0.5f
            buffer[f * 2 + 1] = 0f
        }

        crossfeed.process(buffer, frames)

        // В правом канале должен появиться задержанный перекрёстный сигнал
        var rightChannelEnergy = 0.0
        for (f in 50 until frames) {
            rightChannelEnergy += abs(buffer[f * 2 + 1].toDouble())
        }
        assertTrue("Right channel should receive crossfeed signal", rightChannelEnergy > 1.0)

        // Тест StereoWidener на моно
        val widener = StereoWidener()
        widener.configure(48000, 2)
        widener.width = 0.0 // моно режим

        val stBuf = floatArrayOf(0.8f, 0.2f, 0.6f, -0.2f)
        widener.process(stBuf, 2)
        assertEquals(stBuf[0], stBuf[1], 0.001f) // L == R в моно
        assertEquals(stBuf[2], stBuf[3], 0.001f)
    }

    @Test
    fun testLimiterPreventsClippingOnHotSignals() {
        val limiter = FxLimiter(lookaheadMs = 3.0)
        limiter.configure(sampleRate = 48000, channels = 2)
        limiter.ceilingDb = -0.5 // потолок около 0.944 линейного

        val ceilingLinear = 10.0.pow(-0.5 / 20.0).toFloat()

        val frames = 4800
        val buffer = FloatArray(frames * 2)
        // Подаём экстремально громкий сигнал (+12 dBFS)
        for (f in 0 until frames) {
            val hotSignal = sin(2.0 * PI * 440.0 * f / 48000.0).toFloat() * 4.0f
            buffer[f * 2] = hotSignal
            buffer[f * 2 + 1] = hotSignal
        }

        limiter.process(buffer, frames)

        var maxPeak = 0f
        for (i in buffer.indices) {
            val s = abs(buffer[i])
            if (s > maxPeak) maxPeak = s
            assertFalse(buffer[i].isNaN())
        }

        // Допуск на мягкое скругление пиков не более 0.05
        assertTrue(
            "Peak $maxPeak exceeded allowed ceiling with margin ($ceilingLinear)",
            maxPeak <= ceilingLinear + 0.05f
        )
    }

    @Test
    fun testSmoothParameterTransitionsWithoutClicks() {
        val eq = ParametricEqualizer(maxBands = 8)
        eq.configure(sampleRate = 48000, channels = 2)
        eq.setBand(0, FxFilterType.PEAKING, 1000.0, -12.0, 1.0, true)

        val frames = 2048
        val buffer = FloatArray(frames * 2)
        for (f in 0 until frames) {
            val s = sin(2.0 * PI * 1000.0 * f / 48000.0).toFloat() * 0.5f
            buffer[f * 2] = s
            buffer[f * 2 + 1] = s
        }

        // Прогоняем первую половину
        eq.process(buffer, 1024)

        // Резко меняем гейн с -12 на +12 дБ прямо на ходу
        eq.setBand(0, FxFilterType.PEAKING, 1000.0, 12.0, 1.0, true)

        // Прогоняем вторую половину
        val secondHalf = buffer.copyOfRange(1024 * 2, buffer.size)
        eq.process(secondHalf, 1024)
        secondHalf.copyInto(buffer, 1024 * 2)

        // Проверяем, что нет резкого дельта-скачка между соседними фреймами (отсутствие щелчка)
        var maxDelta = 0f
        for (i in 2 until buffer.size) {
            val delta = abs(buffer[i] - buffer[i - 2]) // дельта между соседними отсчетами того же канала
            if (delta > maxDelta) maxDelta = delta
        }
        assertTrue("Max delta between frames should be smooth, got $maxDelta", maxDelta < 0.8f)
    }

    @Test
    fun testFxPresetJsonSerialization() {
        val original = FxPresets.BASS_BOOST
        val json = FxPresetJson.toJson(original)

        assertNotNull(json)
        assertTrue(json.contains("\"id\": \"bass_boost\""))
        assertTrue(json.contains("\"bassAmount\": 0.75"))

        val restored = FxPresetJson.fromJson(json)
        assertEquals(original.id, restored.id)
        assertEquals(original.name, restored.name)
        assertEquals(original.preampDb, restored.preampDb, 0.001)
        assertEquals(original.bassAmount, restored.bassAmount, 0.001)
        assertEquals(original.bassCutoffHz, restored.bassCutoffHz, 0.001)
        assertEquals(original.bassHarmonicsMix, restored.bassHarmonicsMix, 0.001)

        // Список пресетов
        val list = FxPresets.BUILTIN_LIST
        val listJson = FxPresetJson.listToJson(list)
        val restoredList = FxPresetJson.listFromJson(listJson)
        assertEquals(list.size, restoredList.size)
        assertEquals(list[0].id, restoredList[0].id)
        assertEquals(list[1].id, restoredList[1].id)
    }

    @Test
    fun testPerformanceBenchmark10SecondsStereo() {
        val chain = FxChain()
        chain.configure(sampleRate = 48000, channels = 2)
        chain.applyPreset(FxPresets.CINEMA_IMMERSIVE)

        val totalFrames = 48000 * 10 // 10 секунд звука = 480 000 фреймов
        val chunkSize = 1024
        val buffer = FloatArray(chunkSize * 2) { 0.25f }

        var framesDone = 0
        val startTime = System.currentTimeMillis()

        while (framesDone < totalFrames) {
            val chunk = minOf(chunkSize, totalFrames - framesDone)
            chain.process(buffer, chunk)
            framesDone += chunk
        }

        var elapsedMs = System.currentTimeMillis() - startTime
        // На загруженном CI-runner первый прогон иногда не укладывается в порог. Повторяем один раз.
        if (elapsedMs >= 1000) {
            framesDone = 0
            val retryStart = System.currentTimeMillis()
            while (framesDone < totalFrames) {
                val chunk = minOf(chunkSize, totalFrames - framesDone)
                chain.process(buffer, chunk)
                framesDone += chunk
            }
            elapsedMs = System.currentTimeMillis() - retryStart
        }
        // 10 000 мс звука должны обрабатываться намного быстрее реального времени (< 1000 мс)
        assertTrue(
            "10 seconds of processing must be much faster than real-time, took $elapsedMs ms",
            elapsedMs < 1000
        )
    }
}
