// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import com.yai.player.core.audio.AudioEffect

/**
 * Усилитель баса «Супербас» с психоакустической генерацией гармоник.
 *
 * Сочетает:
 * 1. Физический подъём низких частот (Low-shelf фильтр).
 * 2. Генератор высших гармоник баса (эффект «виртуального баса» / missing fundamental):
 *    выделяет низкий бас, насыщает его нелинейным преобразованием для генерации 2-й и 3-й
 *    гармоник (100–250 Гц) и подмешивает обратно. Динамики телефонов и ТВ физически не могут
 *    воспроизвести 40–70 Гц, но человеческий слух восстанавливает исходную фундаментальную ноту
 *    по её гармоникам.
 */
class SuperBass : AudioEffect {
    var enabled: Boolean = true

    /** Интенсивность эффекта от 0.0 (выключен) до 1.0 (максимум). */
    var amount: Double = 0.5
        set(value) {
            val clamped = value.coerceIn(0.0, 1.0)
            if (field != clamped) {
                field = clamped
                updateFilters()
            }
        }

    /** Частота среза баса в Гц (40..150 Гц, по умолчанию 80 Гц). */
    var cutoffHz: Double = 80.0
        set(value) {
            val clamped = value.coerceIn(40.0, 150.0)
            if (field != clamped) {
                field = clamped
                updateFilters()
            }
        }

    /** Доля психоакустических гармоник в эффекте (0.0 — только shelf, 1.0 — максимальные гармоники). */
    var harmonicsMix: Double = 0.5
        set(value) {
            field = value.coerceIn(0.0, 1.0)
        }

    private var sampleRate = 48000
    private var channels = 2

    // Биквады:
    // 1. Low shelf для физического баса
    private val shelfCoeffs = DoubleArray(FxBiquadDesign.COEFFICIENTS)
    private var shelfStates = DoubleArray(0)

    // 2. Low pass для выделения баса перед генерацией гармоник
    private val extractCoeffs = DoubleArray(FxBiquadDesign.COEFFICIENTS)
    private var extractStates = DoubleArray(0)

    // 3. High pass для отсечения суб-баса и постоянной составляющей после насыщения
    private val cleanupCoeffs = DoubleArray(FxBiquadDesign.COEFFICIENTS)
    private var cleanupStates = DoubleArray(0)

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        shelfStates = DoubleArray(channels * 2)
        extractStates = DoubleArray(channels * 2)
        cleanupStates = DoubleArray(channels * 2)
        updateFilters()
    }

    override fun reset() {
        shelfStates.fill(0.0)
        extractStates.fill(0.0)
        cleanupStates.fill(0.0)
    }

    override val latencyFrames: Int get() = 0

    private fun updateFilters() {
        if (sampleRate <= 0) return
        val sr = sampleRate.toDouble()
        val boostDb = amount * 12.0 // до +12 дБ

        // Low shelf
        FxBiquadDesign.design(
            type = FxFilterType.LOW_SHELF,
            sampleRate = sr,
            frequencyHz = cutoffHz,
            gainDb = boostDb,
            q = 0.707,
            out = shelfCoeffs,
            offset = 0
        )

        // Low pass для извлечения баса
        FxBiquadDesign.design(
            type = FxFilterType.LOW_PASS,
            sampleRate = sr,
            frequencyHz = cutoffHz * 1.2,
            gainDb = 0.0,
            q = 0.707,
            out = extractCoeffs,
            offset = 0
        )

        // High pass для очистки гармоник от DC и инфранизких
        FxBiquadDesign.design(
            type = FxFilterType.HIGH_PASS,
            sampleRate = sr,
            frequencyHz = 90.0,
            gainDb = 0.0,
            q = 0.707,
            out = cleanupCoeffs,
            offset = 0
        )
    }

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || amount <= 0.0 || frames <= 0 || channels <= 0) return

        val chs = channels
        val hMix = (harmonicsMix * amount * 0.7).toFloat()
        val doHarmonics = hMix > 0.001f

        // Коэффициенты Low shelf
        val sb0 = shelfCoeffs[0]
        val sb1 = shelfCoeffs[1]
        val sb2 = shelfCoeffs[2]
        val sa1 = shelfCoeffs[3]
        val sa2 = shelfCoeffs[4]

        // Коэффициенты Extract LP
        val eb0 = extractCoeffs[0]
        val eb1 = extractCoeffs[1]
        val eb2 = extractCoeffs[2]
        val ea1 = extractCoeffs[3]
        val ea2 = extractCoeffs[4]

        // Коэффициенты Cleanup HP
        val cb0 = cleanupCoeffs[0]
        val cb1 = cleanupCoeffs[1]
        val cb2 = cleanupCoeffs[2]
        val ca1 = cleanupCoeffs[3]
        val ca2 = cleanupCoeffs[4]

        for (ch in 0 until chs) {
            val so = ch * 2
            var sz1 = shelfStates[so]
            var sz2 = shelfStates[so + 1]

            var ez1 = extractStates[so]
            var ez2 = extractStates[so + 1]

            var cz1 = cleanupStates[so]
            var cz2 = cleanupStates[so + 1]

            var idx = ch
            for (f in 0 until frames) {
                val input = buffer[idx].toDouble()

                // 1. Физический shelf
                val shelfOut = sb0 * input + sz1
                sz1 = sb1 * input - sa1 * shelfOut + sz2
                sz2 = sb2 * input - sa2 * shelfOut

                var output = shelfOut

                // 2. Генератор гармоник
                if (doHarmonics) {
                    val bass = eb0 * input + ez1
                    ez1 = eb1 * input - ea1 * bass + ez2
                    ez2 = eb2 * input - ea2 * bass

                    // Мягкое кубическое насыщение: y = 1.5*x - 0.5*x^3
                    val saturated = when {
                        bass > 1.0 -> 1.0
                        bass < -1.0 -> -1.0
                        else -> 1.5 * bass - 0.5 * bass * bass * bass
                    }
                    val harmonicOnly = saturated - bass

                    // Фильтрация гармоник от инфранизких
                    val cleanHarmonic = cb0 * harmonicOnly + cz1
                    cz1 = cb1 * harmonicOnly - ca1 * cleanHarmonic + cz2
                    cz2 = cb2 * harmonicOnly - ca2 * cleanHarmonic

                    output += cleanHarmonic * hMix
                }

                buffer[idx] = output.toFloat()
                idx += chs
            }

            shelfStates[so] = if (kotlin.math.abs(sz1) < 1e-30) 0.0 else sz1
            shelfStates[so + 1] = if (kotlin.math.abs(sz2) < 1e-30) 0.0 else sz2

            extractStates[so] = if (kotlin.math.abs(ez1) < 1e-30) 0.0 else ez1
            extractStates[so + 1] = if (kotlin.math.abs(ez2) < 1e-30) 0.0 else ez2

            cleanupStates[so] = if (kotlin.math.abs(cz1) < 1e-30) 0.0 else cz1
            cleanupStates[so + 1] = if (kotlin.math.abs(cz2) < 1e-30) 0.0 else cz2
        }
    }
}
