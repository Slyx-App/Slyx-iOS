// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import com.yai.player.core.audio.AudioEffect

enum class GraphicEqMode {
    BANDS_10,
    BANDS_31
}

/**
 * Графический эквалайзер на 10 и 31 полосу по стандартам ISO.
 */
class GraphicEqualizer(var mode: GraphicEqMode = GraphicEqMode.BANDS_10) : AudioEffect {
    private val bank = FxBiquadBank(31)
    private var sampleRate = 48000
    private var channels = 2

    private val gains10 = DoubleArray(FREQS_10.size)
    private val gains31 = DoubleArray(FREQS_31.size)

    var enabled: Boolean = true

    val bandCount: Int
        get() = if (mode == GraphicEqMode.BANDS_10) FREQS_10.size else FREQS_31.size

    val frequencies: DoubleArray
        get() = if (mode == GraphicEqMode.BANDS_10) FREQS_10 else FREQS_31

    fun getBandGain(index: Int): Double {
        return if (mode == GraphicEqMode.BANDS_10) {
            require(index in gains10.indices) { "10-band index $index out of bounds" }
            gains10[index]
        } else {
            require(index in gains31.indices) { "31-band index $index out of bounds" }
            gains31[index]
        }
    }

    fun setBandGain(index: Int, gainDb: Double) {
        val clamped = gainDb.coerceIn(-24.0, 24.0)
        if (mode == GraphicEqMode.BANDS_10) {
            require(index in gains10.indices) { "10-band index $index out of bounds" }
            if (gains10[index] == clamped) return
            gains10[index] = clamped
        } else {
            require(index in gains31.indices) { "31-band index $index out of bounds" }
            if (gains31[index] == clamped) return
            gains31[index] = clamped
        }
        recalculateFilters(crossfade = true)
    }

    fun setAllGains(gains: DoubleArray) {
        val target = if (mode == GraphicEqMode.BANDS_10) gains10 else gains31
        val len = minOf(gains.size, target.size)
        for (i in 0 until len) {
            target[i] = gains[i].coerceIn(-24.0, 24.0)
        }
        recalculateFilters(crossfade = true)
    }

    fun resetGains() {
        gains10.fill(0.0)
        gains31.fill(0.0)
        recalculateFilters(crossfade = true)
    }

    fun switchMode(newMode: GraphicEqMode) {
        if (mode != newMode) {
            mode = newMode
            recalculateFilters(crossfade = false)
        }
    }

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        bank.configure(sampleRate, channels)
        recalculateFilters(crossfade = false)
    }

    override fun reset() {
        bank.reset()
    }

    override val latencyFrames: Int get() = 0

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || frames <= 0 || channels <= 0) return
        bank.process(buffer, frames)
    }

    private fun recalculateFilters(crossfade: Boolean) {
        val freqs = if (mode == GraphicEqMode.BANDS_10) FREQS_10 else FREQS_31
        val gains = if (mode == GraphicEqMode.BANDS_10) gains10 else gains31
        val q = if (mode == GraphicEqMode.BANDS_10) Q_10 else Q_31
        val sr = sampleRate.toDouble()
        val staging = bank.stagingCoefficients()

        var activeCount = 0
        for (i in freqs.indices) {
            val g = gains[i]
            if (g != 0.0) {
                val f = freqs[i]
                val offset = activeCount * FxBiquadDesign.COEFFICIENTS
                FxBiquadDesign.design(
                    type = FxFilterType.PEAKING,
                    sampleRate = sr,
                    frequencyHz = f,
                    gainDb = g,
                    q = q,
                    out = staging,
                    offset = offset
                )
                activeCount++
            }
        }

        bank.commit(activeCount, if (crossfade) 512 else 0)
    }

    companion object {
        val FREQS_10 = doubleArrayOf(
            31.25, 62.5, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0
        )
        // Q = 1 / (2^(1/2) - 2^(-1/2)) ~= 1.414 (1 octave bandwidth)
        private const val Q_10 = 1.41421356

        val FREQS_31 = doubleArrayOf(
            20.0, 25.0, 31.5, 40.0, 50.0, 63.0, 80.0, 100.0, 125.0, 160.0, 200.0, 250.0,
            315.0, 400.0, 500.0, 630.0, 800.0, 1000.0, 1250.0, 1600.0, 2000.0, 2500.0,
            3150.0, 4000.0, 5000.0, 6300.0, 8000.0, 10000.0, 12500.0, 16000.0, 20000.0
        )
        // Q = 1 / (2^(1/6) - 2^(-1/6)) ~= 4.318 (1/3 octave bandwidth)
        private const val Q_31 = 4.318465
    }
}
