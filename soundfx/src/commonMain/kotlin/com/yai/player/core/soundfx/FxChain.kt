// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import com.yai.player.core.audio.AudioEffect

/**
 * Комплексная звуковая цепочка SHIKARDOS / SlyX AudioFX.
 *
 * Порядок обработки:
 * 1. Выравнивание громкости ([leveler])
 * 2. Параметрический эквалайзер ([parametricEq])
 * 3. Графический эквалайзер ([graphicEq])
 * 4. Усилитель баса / Супербас ([superBass])
 * 5. Акустический Crossfeed для наушников ([crossfeed])
 * 6. Расширение стереосцены Mid-Side ([stereoWidener])
 * 7. Пространственная реверберация ([reverb])
 * 8. Динамический компрессор ([compressor])
 * 9. Защитный лимитер от клиппинга ([limiter])
 *
 * Поддерживает плавный байпас (bypass) без щелчков и применение пресетов [applyPreset].
 */
class FxChain : AudioEffect {
    val leveler = FxLoudnessLeveler()
    val parametricEq = ParametricEqualizer(maxBands = 16)
    val graphicEq = GraphicEqualizer(mode = GraphicEqMode.BANDS_10)
    val superBass = SuperBass()
    val crossfeed = Crossfeed()
    val stereoWidener = StereoWidener()
    val reverb = Reverb()
    val compressor = FxCompressor()
    val limiter = FxLimiter(lookaheadMs = 3.0, releaseMs = 50.0)

    private val allEffects = arrayOf<AudioEffect>(
        leveler,
        parametricEq,
        graphicEq,
        superBass,
        crossfeed,
        stereoWidener,
        reverb,
        compressor,
        limiter
    )

    /** Главный выключатель всей обработки звука. */
    var masterEnabled: Boolean = true
        set(value) {
            if (field != value) {
                field = value
                bypassCrossfadeRemaining = BYPASS_CROSSFADE_FRAMES
            }
        }

    private var sampleRate = 48000
    private var channels = 2

    // Буфер для плавного перехода при включении/выключении masterEnabled
    private var dryScratch = FloatArray(0)
    private var bypassCrossfadeRemaining = 0

    override fun configure(sampleRate: Int, channels: Int) {
        this.sampleRate = sampleRate
        this.channels = channels
        for (effect in allEffects) {
            effect.configure(sampleRate, channels)
        }
        dryScratch = FloatArray(CHUNK_SIZE * channels)
        bypassCrossfadeRemaining = 0
    }

    override fun reset() {
        for (effect in allEffects) {
            effect.reset()
        }
        bypassCrossfadeRemaining = 0
    }

    override val latencyFrames: Int
        get() {
            var total = 0
            for (effect in allEffects) {
                total += effect.latencyFrames
            }
            return total
        }

    /** Применяет настройки из профиля [preset]. */
    fun applyPreset(preset: FxPreset) {
        parametricEq.preampDb = preset.preampDb
        parametricEq.setBands(preset.parametricBands)

        graphicEq.setAllGains(preset.graphic10Gains)

        superBass.enabled = preset.bassEnabled
        superBass.amount = preset.bassAmount
        superBass.cutoffHz = preset.bassCutoffHz
        superBass.harmonicsMix = preset.bassHarmonicsMix

        crossfeed.enabled = preset.crossfeedLevel != CrossfeedLevel.OFF
        crossfeed.level = preset.crossfeedLevel

        stereoWidener.width = preset.stereoWidth

        reverb.enabled = preset.reverbEnabled
        reverb.roomSize = preset.reverbRoomSize
        reverb.wetDryMix = preset.reverbWetMix

        compressor.enabled = preset.compressorEnabled
        compressor.thresholdDb = preset.compressorThresholdDb
        compressor.ratio = preset.compressorRatio

        leveler.enabled = preset.levelerEnabled
        leveler.targetLufs = preset.levelerTargetLufs
    }

    override fun process(buffer: FloatArray, frames: Int) {
        if (frames <= 0 || channels <= 0) return

        // Если выключено и нет активного перехода — чистый сквозной проход
        if (!masterEnabled && bypassCrossfadeRemaining == 0) return

        if (bypassCrossfadeRemaining > 0) {
            // Обработка блоками с плавным кроссфейдом между сухим сигналом и обработанным
            var processed = 0
            val chs = channels
            while (processed < frames) {
                val chunk = minOf(frames - processed, CHUNK_SIZE, bypassCrossfadeRemaining)
                val offset = processed * chs
                val len = chunk * chs

                // Запоминаем сухой сигнал
                buffer.copyInto(dryScratch, 0, offset, offset + len)

                // Обрабатываем буфер
                processInternal(buffer, processed, chunk)

                val invTotal = 1.0f / BYPASS_CROSSFADE_FRAMES
                var t = (BYPASS_CROSSFADE_FRAMES - bypassCrossfadeRemaining) * invTotal
                var idx = offset
                var dryIdx = 0

                for (f in 0 until chunk) {
                    t += invTotal
                    val clampedT = t.coerceIn(0f, 1f)
                    // S-curve плавность
                    val sCurve = clampedT * clampedT * (3.0f - 2.0f * clampedT)
                    val wetMix = if (masterEnabled) sCurve else (1.0f - sCurve)
                    val dryMix = 1.0f - wetMix

                    for (c in 0 until chs) {
                        buffer[idx] = dryScratch[dryIdx] * dryMix + buffer[idx] * wetMix
                        idx++
                        dryIdx++
                    }
                }

                bypassCrossfadeRemaining -= chunk
                processed += chunk
            }
        } else {
            // Обычная последовательная обработка в цепочке
            for (effect in allEffects) {
                effect.process(buffer, frames)
            }
        }
    }

    private fun processInternal(buffer: FloatArray, frameOffset: Int, frames: Int) {
        if (frameOffset == 0 && frames == buffer.size / channels) {
            for (effect in allEffects) {
                effect.process(buffer, frames)
            }
        } else {
            // Выделяем временную область во внутреннем окне
            val chs = channels
            val offset = frameOffset * chs
            val subArray = buffer.copyOfRange(offset, offset + frames * chs)
            for (effect in allEffects) {
                effect.process(subArray, frames)
            }
            subArray.copyInto(buffer, offset, 0, frames * chs)
        }
    }

    companion object {
        private const val CHUNK_SIZE = 1024
        private const val BYPASS_CROSSFADE_FRAMES = 512
    }
}
