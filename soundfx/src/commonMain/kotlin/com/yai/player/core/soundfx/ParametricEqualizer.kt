// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import com.yai.player.core.audio.AudioEffect
import kotlin.math.exp

/**
 * Описание одной полосы параметрического эквалайзера.
 */
data class ParametricBand(
    var type: FxFilterType = FxFilterType.PEAKING,
    var frequencyHz: Double = 1000.0,
    var gainDb: Double = 0.0,
    var q: Double = 1.0,
    var enabled: Boolean = true
) {
    fun copy(): ParametricBand = ParametricBand(type, frequencyHz, gainDb, q, enabled)
}

/**
 * Параметрический эквалайзер на 10-16 полос с плавной перестройкой фильтров без щелчков.
 */
class ParametricEqualizer(val maxBands: Int = 16) : AudioEffect {
    private val bank = FxBiquadBank(maxBands)
    private var sampleRate = 48000
    private var channels = 2

    private val bandsInternal = Array(maxBands) { i ->
        val defaultFreqs = doubleArrayOf(
            31.25, 62.5, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
            120.0, 2500.0, 6000.0, 12000.0, 14000.0, 18000.0
        )
        val f = if (i < defaultFreqs.size) defaultFreqs[i] else 1000.0
        ParametricBand(FxFilterType.PEAKING, f, 0.0, 1.0, enabled = false)
    }

    var preampDb: Double = 0.0
        set(value) {
            field = value.coerceIn(-24.0, 24.0)
            targetPreampGain = exp(field * LN10_OVER_20)
        }

    private var currentPreampGain = 1.0
    private var targetPreampGain = 1.0
    var enabled: Boolean = true

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        bank.configure(sampleRate, channels)
        recalculateFilters(crossfade = false)
    }

    override fun reset() {
        bank.reset()
        currentPreampGain = targetPreampGain
    }

    override val latencyFrames: Int get() = 0

    val bandsCount: Int get() = maxBands

    fun getBand(index: Int): ParametricBand {
        require(index in 0 until maxBands) { "Band index $index out of bounds 0..${maxBands - 1}" }
        return bandsInternal[index]
    }

    fun setBand(
        index: Int,
        type: FxFilterType,
        frequencyHz: Double,
        gainDb: Double,
        q: Double,
        enabled: Boolean = true
    ) {
        require(index in 0 until maxBands) { "Band index $index out of bounds 0..${maxBands - 1}" }
        val b = bandsInternal[index]
        b.type = type
        b.frequencyHz = frequencyHz.coerceIn(10.0, 24000.0)
        b.gainDb = gainDb.coerceIn(-30.0, 30.0)
        b.q = q.coerceIn(0.1, 40.0)
        b.enabled = enabled
        recalculateFilters(crossfade = true)
    }

    fun setBands(newBands: List<ParametricBand>) {
        val count = minOf(newBands.size, maxBands)
        for (i in 0 until count) {
            val src = newBands[i]
            bandsInternal[i].type = src.type
            bandsInternal[i].frequencyHz = src.frequencyHz.coerceIn(10.0, 24000.0)
            bandsInternal[i].gainDb = src.gainDb.coerceIn(-30.0, 30.0)
            bandsInternal[i].q = src.q.coerceIn(0.1, 40.0)
            bandsInternal[i].enabled = src.enabled
        }
        for (i in count until maxBands) {
            bandsInternal[i].enabled = false
        }
        recalculateFilters(crossfade = true)
    }

    fun recalculateFilters(crossfade: Boolean = true) {
        val staging = bank.stagingCoefficients()
        var activeSections = 0
        val sr = sampleRate.toDouble()

        for (i in 0 until maxBands) {
            val b = bandsInternal[i]
            if (b.enabled && (b.gainDb != 0.0 || b.type == FxFilterType.LOW_PASS || b.type == FxFilterType.HIGH_PASS || b.type == FxFilterType.NOTCH)) {
                val offset = activeSections * FxBiquadDesign.COEFFICIENTS
                FxBiquadDesign.design(
                    type = b.type,
                    sampleRate = sr,
                    frequencyHz = b.frequencyHz,
                    gainDb = b.gainDb,
                    q = b.q,
                    out = staging,
                    offset = offset
                )
                activeSections++
            }
        }

        bank.commit(activeSections, if (crossfade) 512 else 0)
    }

    /**
     * Возвращает расчётную суммарную АЧХ в дБ на частоте [frequencyHz] для отображения в интерфейсе.
     */
    fun responseDb(frequencyHz: Double): Double {
        var totalDb = preampDb
        val sr = sampleRate.toDouble()
        val temp = DoubleArray(FxBiquadDesign.COEFFICIENTS)

        for (i in 0 until maxBands) {
            val b = bandsInternal[i]
            if (b.enabled) {
                FxBiquadDesign.design(
                    type = b.type,
                    sampleRate = sr,
                    frequencyHz = b.frequencyHz,
                    gainDb = b.gainDb,
                    q = b.q,
                    out = temp,
                    offset = 0
                )
                totalDb += FxBiquadDesign.magnitudeDb(temp, 0, frequencyHz, sr)
            }
        }
        return totalDb
    }

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || frames <= 0 || channels <= 0) return

        // Плавное применение preamp
        if (currentPreampGain != targetPreampGain) {
            val step = (targetPreampGain - currentPreampGain) / frames.toDouble()
            var gain = currentPreampGain
            var idx = 0
            for (f in 0 until frames) {
                gain += step
                val g = gain.toFloat()
                for (c in 0 until channels) {
                    buffer[idx] *= g
                    idx++
                }
            }
            currentPreampGain = targetPreampGain
        } else if (currentPreampGain != 1.0) {
            val g = currentPreampGain.toFloat()
            val totalSamples = frames * channels
            for (i in 0 until totalSamples) {
                buffer[i] *= g
            }
        }

        bank.process(buffer, frames)
    }

    companion object {
        private const val LN10_OVER_20 = 0.11512925464970229
    }
}
