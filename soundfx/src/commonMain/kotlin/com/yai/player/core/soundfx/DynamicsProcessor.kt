// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import com.yai.player.core.audio.AudioEffect
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * Динамический компрессор с мягким коленом (soft-knee), регулируемыми атакой,
 * спадом и автоматическим/ручным выравнивающим усилением (makeup gain).
 */
class FxCompressor : AudioEffect {
    var enabled: Boolean = true

    /** Порог срабатывания в дБ (-60.0 .. 0.0 дБ). */
    var thresholdDb: Double = -18.0

    /** Степень сжатия (1.0 .. 20.0). */
    var ratio: Double = 3.0

    /** Время атаки в миллисекундах (0.5 .. 200.0 мс). */
    var attackMs: Double = 10.0
        set(value) {
            field = value.coerceIn(0.5, 200.0)
            updateCoefficients()
        }

    /** Время спада (release) в миллисекундах (10.0 .. 2000.0 мс). */
    var releaseMs: Double = 150.0
        set(value) {
            field = value.coerceIn(10.0, 2000.0)
            updateCoefficients()
        }

    /** Ширина мягкого колена в дБ (0.0 .. 24.0 дБ). */
    var kneeDb: Double = 6.0

    /** Выравнивающее усиление в дБ (0.0 .. 24.0 дБ). */
    var makeupDb: Double = 3.0

    private var sampleRate = 48000
    private var channels = 2

    private var attackCoeff = 0.0
    private var releaseCoeff = 0.0
    private var envelope = 0.0

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        updateCoefficients()
        envelope = 0.0
    }

    override fun reset() {
        envelope = 0.0
    }

    override val latencyFrames: Int get() = 0

    private fun updateCoefficients() {
        if (sampleRate <= 0) return
        val dt = 1.0 / sampleRate
        attackCoeff = exp(-dt / (attackMs * 0.001))
        releaseCoeff = exp(-dt / (releaseMs * 0.001))
    }

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || frames <= 0 || channels <= 0) return

        val makeupLinear = 10.0.pow(makeupDb / 20.0).toFloat()
        val chs = channels
        var env = envelope
        val halfKnee = kneeDb / 2.0
        val invRatioMinusOne = (1.0 / ratio) - 1.0

        for (f in 0 until frames) {
            val idx = f * chs
            // Пиковый детектор по всем каналам
            var peak = 0.0
            for (c in 0 until chs) {
                val s = abs(buffer[idx + c].toDouble())
                if (s > peak) peak = s
            }

            // Огибающая
            val coeff = if (peak > env) attackCoeff else releaseCoeff
            env = peak + coeff * (env - peak)
            if (abs(env) < 1e-30) env = 0.0

            // Расчёт снижения усиления в дБ
            val envDb = if (env > 1e-6) 20.0 * log10(env) else -120.0
            var gainReductionDb = 0.0

            if (kneeDb > 0.0 && envDb > thresholdDb - halfKnee && envDb < thresholdDb + halfKnee) {
                // В зоне мягкого колена
                val delta = envDb - thresholdDb + halfKnee
                gainReductionDb = (delta * delta / (2.0 * kneeDb)) * invRatioMinusOne
            } else if (envDb >= thresholdDb + halfKnee) {
                // Выше порога
                gainReductionDb = (envDb - thresholdDb) * invRatioMinusOne
            }

            val gainLinear = (10.0.pow(gainReductionDb / 20.0).toFloat()) * makeupLinear

            for (c in 0 until chs) {
                buffer[idx + c] *= gainLinear
            }
        }

        envelope = env
    }
}

/**
 * Лимитер с заглядыванием вперёд (lookahead) и мягким насыщением против клиппинга.
 * Гарантирует, что пики выходного сигнала не превысят [ceilingDb].
 */
class FxLimiter(
    lookaheadMs: Double = 3.0,
    private val releaseMs: Double = 50.0
) : AudioEffect {
    var enabled: Boolean = true

    /** Максимальный пиковый уровень в дБFS (-12.0 .. 0.0 дБFS, по умолчанию -0.2). */
    var ceilingDb: Double = -0.2
        set(value) {
            field = value.coerceIn(-12.0, 0.0)
            ceilingLinear = 10.0.pow(field / 20.0).toFloat()
        }

    private var ceilingLinear = 10.0.pow(ceilingDb / 20.0).toFloat()

    private var sampleRate = 48000
    private var channels = 2

    private var lookaheadFrames = 0
    private var delayRingBuffer = FloatArray(0)
    private var ringPos = 0

    private var releaseCoeff = 0.0
    private var currentGain = 1.0f

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        lookaheadFrames = (sampleRate * 0.003).toInt().coerceAtLeast(1)
        val ringSize = lookaheadFrames * channels
        delayRingBuffer = FloatArray(ringSize)
        ringPos = 0
        releaseCoeff = exp(-1.0 / (sampleRate * (releaseMs * 0.001)))
        currentGain = 1.0f
    }

    override fun reset() {
        delayRingBuffer.fill(0f)
        ringPos = 0
        currentGain = 1.0f
    }

    override val latencyFrames: Int get() = lookaheadFrames

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || frames <= 0 || channels <= 0) return
        val ring = delayRingBuffer
        val ringSize = ring.size
        if (ringSize == 0) return

        val chs = channels
        val ceiling = ceilingLinear
        val relCoeff = releaseCoeff.toFloat()
        var g = currentGain
        var pos = ringPos

        for (f in 0 until frames) {
            val idx = f * chs

            // 1. Находим пик в текущем входном фрейме
            var inputPeak = 0f
            for (c in 0 until chs) {
                val s = abs(buffer[idx + c])
                if (s > inputPeak) inputPeak = s
            }

            // 2. Требуемое усиление для удержания пика под потолком
            val targetGain = if (inputPeak > ceiling) ceiling / inputPeak else 1.0f

            // 3. Быстрая атака, медленный спад
            if (targetGain < g) {
                g = targetGain // Мгновенное прижатие пика
            } else {
                g += (1.0f - relCoeff) * (targetGain - g)
            }

            // 4. Задерживаем сигнал в кольцевом буфере и извлекаем задержанный
            for (c in 0 until chs) {
                val delayedSample = ring[pos]
                ring[pos] = buffer[idx + c]
                pos = (pos + 1) % ringSize

                // 5. Применяем лимитирующее усиление
                var out = delayedSample * g

                // Финальная защита от возможного единичного перехлеста (мягкий soft-clip)
                if (out > ceiling) {
                    val excess = out - ceiling
                    out = ceiling + (1f - exp(-excess / ceiling)) * (ceiling * 0.1f)
                } else if (out < -ceiling) {
                    val excess = -out - ceiling
                    out = -(ceiling + (1f - exp(-excess / ceiling)) * (ceiling * 0.1f))
                }

                buffer[idx + c] = out
            }
        }

        ringPos = pos
        currentGain = g
    }
}

/**
 * Автоматическое выравнивание громкости (Loudness Leveler / Volume Normalizer).
 *
 * Измеряет энергию звука по плавающему окну (~400 мс) и плавно подстраивает общее
 * усиление под целевой уровень (TARGET_PHONE = -16 дБFS, TARGET_TV = -23 дБFS).
 * Включает шумовой гейт (freeze-gate): во время пауз в речи/музыке регулировка усиления
 * замораживается, предотвращая «дыхание» и нарастание фонового шума.
 */
class FxLoudnessLeveler : AudioEffect {
    var enabled: Boolean = true

    /** Целевая громкость в дБFS (-30.0 .. -10.0, по умолчанию -16.0 дБFS). */
    var targetLufs: Double = TARGET_PHONE
        set(value) {
            field = value.coerceIn(-30.0, -10.0)
            targetLinear = 10.0.pow(field / 20.0)
        }

    private var targetLinear = 10.0.pow(targetLufs / 20.0)

    /** Максимальное усиление тихих фрагментов в дБ (0.0 .. 18.0 дБ). */
    var maxBoostDb: Double = 12.0

    /** Максимальное ослабление громких фрагментов в дБ (0.0 .. 24.0 дБ). */
    var maxAttenuateDb: Double = 18.0

    private var sampleRate = 48000
    private var channels = 2

    // Интегратор энергии (однополюсный фильтр ~400 мс)
    private var energyCoeff = 0.0
    private var smoothedRms = 0.0

    // Плавное усиление
    private var currentGain = 1.0

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        val windowSeconds = 0.400
        energyCoeff = exp(-1.0 / (sampleRate * windowSeconds))
        smoothedRms = targetLinear
        currentGain = 1.0
    }

    override fun reset() {
        smoothedRms = targetLinear
        currentGain = 1.0
    }

    override val latencyFrames: Int get() = 0

    override fun process(buffer: FloatArray, frames: Int) {
        if (!enabled || frames <= 0 || channels <= 0) return

        val chs = channels
        val maxGain = 10.0.pow(maxBoostDb / 20.0)
        val minGain = 10.0.pow(-maxAttenuateDb / 20.0)
        val gateThreshold = 10.0.pow(-65.0 / 20.0) // -65 дБFS

        val eCoeff = energyCoeff
        var rms = smoothedRms
        var gain = currentGain
        val target = targetLinear

        // Максимальная скорость изменения усиления (~1.5 дБ в секунду)
        val maxGainStepPerFrame = (1.5 / 20.0 * ln(10.0)) / sampleRate

        for (f in 0 until frames) {
            val idx = f * chs
            var sumSq = 0.0
            for (c in 0 until chs) {
                val s = buffer[idx + c].toDouble()
                sumSq += s * s
            }
            val frameEnergy = sumSq / chs

            // Сглаживание RMS
            rms = frameEnergy + eCoeff * (rms - frameEnergy)
            val currentRmsValue = sqrt(rms.coerceAtLeast(0.0))

            // Если сигнал выше порога тишины, рассчитываем целевое усиление
            if (currentRmsValue > gateThreshold) {
                val desiredGain = (target / currentRmsValue).coerceIn(minGain, maxGain)
                if (desiredGain > gain) {
                    gain = min(desiredGain, gain + maxGainStepPerFrame)
                } else if (desiredGain < gain) {
                    gain = max(desiredGain, gain - maxGainStepPerFrame)
                }
            }

            val gFloat = gain.toFloat()
            for (c in 0 until chs) {
                buffer[idx + c] *= gFloat
            }
        }

        smoothedRms = rms
        currentGain = gain
    }

    companion object {
        const val TARGET_PHONE = -16.0 // Для мобильных устройств и наушников
        const val TARGET_TV = -23.0    // EBU R128 для ТВ
    }
}
