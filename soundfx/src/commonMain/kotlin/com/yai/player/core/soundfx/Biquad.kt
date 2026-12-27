// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Типы фильтров второго порядка (biquad).
 */
enum class FxFilterType {
    PEAKING,
    LOW_SHELF,
    HIGH_SHELF,
    LOW_PASS,
    HIGH_PASS,
    BAND_PASS,
    NOTCH
}

/**
 * Расчёт и применение биквадратных фильтров по формулам RBJ Audio EQ Cookbook.
 * Коэффициенты нормированы на a0: b0, b1, b2, a1, a2.
 */
object FxBiquadDesign {
    const val COEFFICIENTS = 5

    fun maxFrequency(sampleRate: Double): Double = sampleRate * 0.49

    fun design(
        type: FxFilterType,
        sampleRate: Double,
        frequencyHz: Double,
        gainDb: Double,
        q: Double,
        out: DoubleArray,
        offset: Int = 0
    ) {
        val f = frequencyHz.coerceIn(10.0, maxFrequency(sampleRate))
        val qq = q.coerceIn(0.1, 40.0)
        val w0 = 2.0 * PI * f / sampleRate
        val cosW = cos(w0)
        val sinW = sin(w0)
        val alpha = sinW / (2.0 * qq)
        val a = 10.0.pow(gainDb / 40.0)

        val b0: Double
        val b1: Double
        val b2: Double
        val a0: Double
        val a1: Double
        val a2: Double

        when (type) {
            FxFilterType.PEAKING -> {
                b0 = 1.0 + alpha * a
                b1 = -2.0 * cosW
                b2 = 1.0 - alpha * a
                a0 = 1.0 + alpha / a
                a1 = -2.0 * cosW
                a2 = 1.0 - alpha / a
            }
            FxFilterType.LOW_SHELF -> {
                val k = 2.0 * sqrt(a) * alpha
                b0 = a * ((a + 1.0) - (a - 1.0) * cosW + k)
                b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW)
                b2 = a * ((a + 1.0) - (a - 1.0) * cosW - k)
                a0 = (a + 1.0) + (a - 1.0) * cosW + k
                a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW)
                a2 = (a + 1.0) + (a - 1.0) * cosW - k
            }
            FxFilterType.HIGH_SHELF -> {
                val k = 2.0 * sqrt(a) * alpha
                b0 = a * ((a + 1.0) + (a - 1.0) * cosW + k)
                b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cosW)
                b2 = a * ((a + 1.0) + (a - 1.0) * cosW - k)
                a0 = (a + 1.0) - (a - 1.0) * cosW + k
                a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cosW)
                a2 = (a + 1.0) - (a - 1.0) * cosW - k
            }
            FxFilterType.LOW_PASS -> {
                b0 = (1.0 - cosW) / 2.0
                b1 = 1.0 - cosW
                b2 = (1.0 - cosW) / 2.0
                a0 = 1.0 + alpha
                a1 = -2.0 * cosW
                a2 = 1.0 - alpha
            }
            FxFilterType.HIGH_PASS -> {
                b0 = (1.0 + cosW) / 2.0
                b1 = -(1.0 + cosW)
                b2 = (1.0 + cosW) / 2.0
                a0 = 1.0 + alpha
                a1 = -2.0 * cosW
                a2 = 1.0 - alpha
            }
            FxFilterType.BAND_PASS -> {
                b0 = alpha
                b1 = 0.0
                b2 = -alpha
                a0 = 1.0 + alpha
                a1 = -2.0 * cosW
                a2 = 1.0 - alpha
            }
            FxFilterType.NOTCH -> {
                b0 = 1.0
                b1 = -2.0 * cosW
                b2 = 1.0
                a0 = 1.0 + alpha
                a1 = -2.0 * cosW
                a2 = 1.0 - alpha
            }
        }

        out[offset] = b0 / a0
        out[offset + 1] = b1 / a0
        out[offset + 2] = b2 / a0
        out[offset + 3] = a1 / a0
        out[offset + 4] = a2 / a0
    }

    fun magnitudeDb(coefficients: DoubleArray, offset: Int, frequencyHz: Double, sampleRate: Double): Double {
        val w = 2.0 * PI * frequencyHz / sampleRate
        val c1 = cos(w)
        val c2 = cos(2.0 * w)
        val b0 = coefficients[offset]
        val b1 = coefficients[offset + 1]
        val b2 = coefficients[offset + 2]
        val a1 = coefficients[offset + 3]
        val a2 = coefficients[offset + 4]
        val num = b0 * b0 + b1 * b1 + b2 * b2 + 2.0 * (b0 * b1 + b1 * b2) * c1 + 2.0 * b0 * b2 * c2
        val den = 1.0 + a1 * a1 + a2 * a2 + 2.0 * (a1 + a1 * a2) * c1 + 2.0 * a2 * c2
        if (num <= 0.0 || den <= 0.0) return -300.0
        return 10.0 * log10(num / den)
    }
}

/**
 * Исполнитель цепочки биквадов для многоканального звука с плавным переходом коэффициентов.
 * Работает в прямой транспонированной форме II (Transposed Direct Form II).
 * Все структуры памяти выделяются заранее в [configure].
 */
class FxBiquadBank(private val maxSections: Int) {
    private var channels = 0
    private var sampleRate = 48000.0

    // Двойной буфер коэффициентов для плавного crossfade без щелчков
    private var coeffsA = DoubleArray(0)
    private var coeffsB = DoubleArray(0)
    private var statesA = DoubleArray(0)
    private var statesB = DoubleArray(0)

    private var sectionsA = 0
    private var sectionsB = 0
    private var activeBank = 0 // 0 = A, 1 = B

    private var crossfadeTotal = 0
    private var crossfadeRemaining = 0
    private var tempScratch = FloatArray(0)

    fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate.toDouble()
        this.channels = channels
        val coeffSize = maxSections * FxBiquadDesign.COEFFICIENTS
        coeffsA = DoubleArray(coeffSize)
        coeffsB = DoubleArray(coeffSize)
        val stateSize = maxSections * channels * 2
        statesA = DoubleArray(stateSize)
        statesB = DoubleArray(stateSize)
        tempScratch = FloatArray(CHUNK_SIZE * channels)
        sectionsA = 0
        sectionsB = 0
        activeBank = 0
        crossfadeTotal = 0
        crossfadeRemaining = 0
    }

    fun reset() {
        statesA.fill(0.0)
        statesB.fill(0.0)
        if (crossfadeRemaining > 0) {
            activeBank = 1 - activeBank
            crossfadeRemaining = 0
        }
    }

    fun stagingCoefficients(): DoubleArray {
        return if (activeBank == 0) coeffsB else coeffsA
    }

    fun commit(sectionCount: Int, crossfadeFrames: Int = 512) {
        val nextBank = 1 - activeBank
        if (nextBank == 0) {
            sectionsA = sectionCount
            statesA.fill(0.0)
        } else {
            sectionsB = sectionCount
            statesB.fill(0.0)
        }

        if (crossfadeFrames <= 0) {
            activeBank = nextBank
            crossfadeRemaining = 0
        } else {
            crossfadeTotal = crossfadeFrames
            crossfadeRemaining = crossfadeFrames
        }
    }

    fun process(buffer: FloatArray, frames: Int) {
        if (channels <= 0 || frames <= 0) return
        var processed = 0
        while (processed < frames) {
            if (crossfadeRemaining == 0) {
                runBank(activeBank, buffer, processed, frames - processed)
                return
            }

            val chunk = minOf(frames - processed, CHUNK_SIZE, crossfadeRemaining)
            val bufferOffset = processed * channels
            val scratchLen = chunk * channels

            // Копируем исходный сигнал в scratch для параллельного прогона второго банка
            buffer.copyInto(tempScratch, 0, bufferOffset, bufferOffset + scratchLen)

            runBank(activeBank, buffer, processed, chunk)
            runBank(1 - activeBank, tempScratch, 0, chunk)

            val invTotal = 1.0 / crossfadeTotal
            var t = (crossfadeTotal - crossfadeRemaining) * invTotal
            var bufIdx = bufferOffset
            var scrIdx = 0

            for (f in 0 until chunk) {
                t += invTotal
                // S-curve интерполяция: 3*t^2 - 2*t^3
                val clampedT = t.coerceIn(0.0, 1.0)
                val mix = (clampedT * clampedT * (3.0 - 2.0 * clampedT)).toFloat()

                for (c in 0 until channels) {
                    val s0 = buffer[bufIdx]
                    val s1 = tempScratch[scrIdx]
                    buffer[bufIdx] = s0 + (s1 - s0) * mix
                    bufIdx++
                    scrIdx++
                }
            }

            crossfadeRemaining -= chunk
            if (crossfadeRemaining == 0) {
                activeBank = 1 - activeBank
            }
            processed += chunk
        }
    }

    private fun runBank(bank: Int, buffer: FloatArray, frameOffset: Int, frames: Int) {
        val sectionCount = if (bank == 0) sectionsA else sectionsB
        if (sectionCount <= 0 || frames <= 0) return

        val coeffs = if (bank == 0) coeffsA else coeffsB
        val states = if (bank == 0) statesA else statesB
        val chs = channels

        for (ch in 0 until chs) {
            for (s in 0 until sectionCount) {
                val coeffOffset = s * FxBiquadDesign.COEFFICIENTS
                val b0 = coeffs[coeffOffset]
                val b1 = coeffs[coeffOffset + 1]
                val b2 = coeffs[coeffOffset + 2]
                val a1 = coeffs[coeffOffset + 3]
                val a2 = coeffs[coeffOffset + 4]

                val stateOffset = (s * chs + ch) * 2
                var z1 = states[stateOffset]
                var z2 = states[stateOffset + 1]

                var idx = frameOffset * chs + ch
                for (f in 0 until frames) {
                    val x = buffer[idx].toDouble()
                    val y = b0 * x + z1
                    z1 = b1 * x - a1 * y + z2
                    z2 = b2 * x - a2 * y
                    buffer[idx] = y.toFloat()
                    idx += chs
                }

                // Защита от денормализованных чисел (denormals)
                states[stateOffset] = if (abs(z1) < TINY) 0.0 else z1
                states[stateOffset + 1] = if (abs(z2) < TINY) 0.0 else z2
            }
        }
    }

    companion object {
        private const val CHUNK_SIZE = 1024
        private const val TINY = 1e-30
    }
}
