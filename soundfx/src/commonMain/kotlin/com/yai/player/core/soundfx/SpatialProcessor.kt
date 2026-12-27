// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import com.yai.player.core.audio.AudioEffect
import kotlin.math.abs

enum class CrossfeedLevel {
    OFF,
    LOW,
    MEDIUM,
    HIGH
}

/**
 * Акустический Crossfeed для наушников (по модели Бауэра / Чу Моя).
 *
 * Устраняет утомляемость при прослушивании в наушниках («звук внутри головы»):
 * в естественных условиях правое ухо слышит сигнал левой колонки с задержкой ~270 мкс
 * и спадом высоких частот из-за огибания головы (головная тень, ~700 Гц).
 */
class Crossfeed : AudioEffect {
    var enabled: Boolean = true
    var level: CrossfeedLevel = CrossfeedLevel.OFF

    private var sampleRate = 48000
    private var channels = 2

    // Кольцевые буферы задержки (макс 64 отсчёта для задержки 200..350 мкс)
    private var delayBufferL = FloatArray(MAX_DELAY)
    private var delayBufferR = FloatArray(MAX_DELAY)
    private var delayPos = 0

    // Однополюсные ФНЧ для сглаживания перекрёстного сигнала
    private var filterStateL = 0.0
    private var filterStateR = 0.0

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        delayBufferL = FloatArray(MAX_DELAY)
        delayBufferR = FloatArray(MAX_DELAY)
        delayPos = 0
        filterStateL = 0.0
        filterStateR = 0.0
    }

    override fun reset() {
        delayBufferL.fill(0f)
        delayBufferR.fill(0f)
        delayPos = 0
        filterStateL = 0.0
        filterStateR = 0.0
    }

    override val latencyFrames: Int get() = 0

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || level == CrossfeedLevel.OFF || channels < 2 || frames <= 0) return

        // Параметры по уровням
        val delaySamples: Int
        val feedGain: Float
        when (level) {
            CrossfeedLevel.OFF -> return
            CrossfeedLevel.LOW -> {
                delaySamples = (sampleRate * 0.00020).toInt().coerceIn(1, MAX_DELAY - 1)
                feedGain = 0.25f // ~ -12 дБ
            }
            CrossfeedLevel.MEDIUM -> {
                delaySamples = (sampleRate * 0.00027).toInt().coerceIn(1, MAX_DELAY - 1)
                feedGain = 0.35f // ~ -9 дБ
            }
            CrossfeedLevel.HIGH -> {
                delaySamples = (sampleRate * 0.00033).toInt().coerceIn(1, MAX_DELAY - 1)
                feedGain = 0.50f // ~ -6 дБ
            }
        }

        // Коэффициент однополюсного ФНЧ (~700 Гц)
        // alpha = dt / (RC + dt)
        val cutoff = 700.0
        val rc = 1.0 / (2.0 * kotlin.math.PI * cutoff)
        val dt = 1.0 / sampleRate
        val alpha = (dt / (rc + dt)).toFloat()

        var pos = delayPos
        val chs = channels

        for (f in 0 until frames) {
            val idx = f * chs
            val inL = buffer[idx]
            val inR = buffer[idx + 1]

            // Запись в буфер задержки
            delayBufferL[pos] = inL
            delayBufferR[pos] = inR

            // Чтение задержанного отсчёта
            val readPos = (pos - delaySamples + MAX_DELAY) and (MAX_DELAY - 1)
            val delayedL = delayBufferL[readPos]
            val delayedR = delayBufferR[readPos]

            pos = (pos + 1) and (MAX_DELAY - 1)

            // ФНЧ для перекрёстного сигнала
            filterStateL += alpha * (delayedL - filterStateL)
            filterStateR += alpha * (delayedR - filterStateR)

            val crossL = (filterStateR * feedGain).toFloat()
            val crossR = (filterStateL * feedGain).toFloat()

            // Нормализация прямого сигнала для сохранения баланса энергии
            val directGain = 1.0f - feedGain * 0.5f

            buffer[idx] = inL * directGain + crossL
            buffer[idx + 1] = inR * directGain + crossR
        }

        delayPos = pos
    }

    companion object {
        private const val MAX_DELAY = 64 // 64 отсчёта при 48 кГц это 1.33 мс (достаточно для 350 мкс)
    }
}

/**
 * Регулятор ширины стереосцены (Mid-Side матрица).
 */
class StereoWidener : AudioEffect {
    var enabled: Boolean = true

    /**
     * Ширина стерео:
     * 0.0 — моно,
     * 1.0 — оригинальное стерео,
     * 2.0 — максимальное расширение стереобазы.
     */
    var width: Double = 1.0
        set(value) {
            field = value.coerceIn(0.0, 2.0)
        }

    private var channels = 2

    override fun configure(sampleRate: Int, channels: Int) {
        this.channels = channels
    }

    override fun reset() {}

    override val latencyFrames: Int get() = 0

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || width == 1.0 || channels < 2 || frames <= 0) return

        val w = width.toFloat()
        val chs = channels

        for (f in 0 until frames) {
            val idx = f * chs
            val left = buffer[idx]
            val right = buffer[idx + 1]

            val mid = (left + right) * 0.5f
            val side = (left - right) * 0.5f

            val sideWide = side * w

            buffer[idx] = mid + sideWide
            buffer[idx + 1] = mid - sideWide
        }
    }
}

/**
 * Пространственная реверберация (Schroeder Reverb):
 * 4 параллельных гребенчатых фильтра (Comb filters) с демпфированием
 * + 2 последовательных всепропускающих фильтра (Allpass filters) для диффузии.
 */
class Reverb : AudioEffect {
    var enabled: Boolean = false

    /** Размер помещения от 0.0 (маленькая комната) до 1.0 (большой зал). */
    var roomSize: Double = 0.5
        set(value) {
            field = value.coerceIn(0.0, 1.0)
        }

    /** Затухание высоких частот (демпфирование) от 0.0 (яркое) до 1.0 (глухое). */
    var damping: Double = 0.3
        set(value) {
            field = value.coerceIn(0.0, 1.0)
        }

    /** Соотношение эффекта wet/dry от 0.0 (только сухой) до 1.0 (только реверберация). */
    var wetDryMix: Double = 0.25
        set(value) {
            field = value.coerceIn(0.0, 1.0)
        }

    private var sampleRate = 48000
    private var channels = 2

    // Гребенчатые фильтры (4 штуки)
    private lateinit var combBuffers: Array<FloatArray>
    private val combIndices = IntArray(4)
    private val combFilters = FloatArray(4)

    // Всепропускающие фильтры (2 штуки)
    private lateinit var allpassBuffers: Array<FloatArray>
    private val allpassIndices = IntArray(2)

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels

        val scale = sampleRate / 44100.0
        val combLengths = intArrayOf(
            (1116 * scale).toInt(),
            (1188 * scale).toInt(),
            (1277 * scale).toInt(),
            (1356 * scale).toInt()
        )
        val allpassLengths = intArrayOf(
            (225 * scale).toInt(),
            (556 * scale).toInt()
        )

        combBuffers = Array(4) { i -> FloatArray(combLengths[i]) }
        combIndices.fill(0)
        combFilters.fill(0f)

        allpassBuffers = Array(2) { i -> FloatArray(allpassLengths[i]) }
        allpassIndices.fill(0)
    }

    override fun reset() {
        if (::combBuffers.isInitialized) {
            for (buf in combBuffers) buf.fill(0f)
            combIndices.fill(0)
            combFilters.fill(0f)
        }
        if (::allpassBuffers.isInitialized) {
            for (buf in allpassBuffers) buf.fill(0f)
            allpassIndices.fill(0)
        }
    }

    override val latencyFrames: Int get() = 0

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || wetDryMix <= 0.0 || frames <= 0 || channels <= 0) return
        if (!::combBuffers.isInitialized) return

        val wet = wetDryMix.toFloat()
        val dry = 1.0f - wet
        val feedback = (0.7f + (roomSize * 0.28).toFloat()).coerceIn(0.1f, 0.98f)
        val damp = damping.toFloat()
        val invDamp = 1.0f - damp
        val chs = channels

        for (f in 0 until frames) {
            val idx = f * chs
            // Моно-сумма для входа ревербератора
            var input = buffer[idx]
            if (chs > 1) input = (input + buffer[idx + 1]) * 0.5f

            // 1. Параллельные гребенчатые фильтры
            var combSum = 0f
            for (c in 0 until 4) {
                val buf = combBuffers[c]
                val p = combIndices[c]
                val out = buf[p]

                // Демпфирующий фильтр низких частот в цепи обратной связи
                var filter = combFilters[c]
                filter = out * invDamp + filter * damp
                combFilters[c] = if (abs(filter) < 1e-30f) 0f else filter

                buf[p] = input + filter * feedback
                combIndices[c] = (p + 1) % buf.size
                combSum += out
            }

            // Масштабирование выхода comb
            var revOut = combSum * 0.25f

            // 2. Последовательные всепропускающие фильтры (диффузоры)
            for (a in 0 until 2) {
                val buf = allpassBuffers[a]
                val p = allpassIndices[a]
                val bufOut = buf[p]
                val allpassFeedback = 0.5f

                val newSample = revOut + bufOut * allpassFeedback
                buf[p] = newSample
                revOut = -revOut * allpassFeedback + bufOut
                allpassIndices[a] = (p + 1) % buf.size
            }

            // Микширование в каналы
            for (c in 0 until chs) {
                buffer[idx + c] = buffer[idx + c] * dry + revOut * wet
            }
        }
    }
}
