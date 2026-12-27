// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

import kotlin.math.abs

/**
 * Парсер форматов AutoEQ (ParametricEQ, GraphicEQ, FixedBandEQ) в пресеты [FxPreset].
 * Чистый Kotlin, без внешних зависимостей.
 */
object AutoEqParser {

    /**
     * Автоматически определяет формат и преобразует текст профиля в [FxPreset].
     */
    fun parse(text: String, id: String = "autoeq_custom", name: String = "AutoEQ Profile"): FxPreset {
        val trimmed = text.trim()
        return when {
            trimmed.contains("GraphicEQ:", ignoreCase = true) -> parseGraphicEq(trimmed, id, name)
            trimmed.contains("Filter", ignoreCase = true) || trimmed.contains("Preamp:", ignoreCase = true) ->
                parseParametricEq(trimmed, id, name)
            else -> parseSimpleGainList(trimmed, id, name)
        }
    }

    /**
     * Разбор формата ParametricEQ.txt:
     * Пример:
     *   Preamp: -6.0 dB
     *   Filter 1: ON PK Fc 31 Hz Gain 5.8 dB Q 1.41
     *   Filter 2: ON LSC Fc 105 Hz Gain 4.5 dB Q 0.71
     *   Filter 3: ON HSC Fc 10000 Hz Gain -3.0 dB Q 0.71
     */
    fun parseParametricEq(text: String, id: String, name: String): FxPreset {
        var preampDb = 0.0
        val bands = mutableListOf<ParametricBand>()

        val lines = text.lines()
        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("#")) continue

            if (line.startsWith("Preamp:", ignoreCase = true)) {
                val valuePart = line.substringAfter(":").trim().removeSuffix("dB").trim()
                preampDb = valuePart.toDoubleOrNull() ?: 0.0
                continue
            }

            if (line.startsWith("Filter", ignoreCase = true)) {
                val band = parseParametricLine(line)
                if (band != null) {
                    bands.add(band)
                }
            }
        }

        // Заполняем 10-полосный эквалайзер для быстрой совместимости
        val g10 = DoubleArray(10)
        for (i in GraphicEqualizer.FREQS_10.indices) {
            val f = GraphicEqualizer.FREQS_10[i]
            // Суммируем воздействие активных полос на частоте стандарта
            var gainAtF = 0.0
            for (b in bands) {
                if (b.enabled && abs(b.frequencyHz - f) / f < 0.25) {
                    gainAtF += b.gainDb
                }
            }
            g10[i] = gainAtF.coerceIn(-24.0, 24.0)
        }

        return FxPreset(
            id = id,
            name = name,
            preampDb = preampDb,
            parametricBands = bands,
            graphic10Gains = g10,
            crossfeedLevel = CrossfeedLevel.OFF
        )
    }

    /**
     * Разбор формата GraphicEQ.txt:
     * Пример:
     *   GraphicEQ: 20 0.0; 25 1.2; 31.5 2.5; 40 3.1; ... ; 20000 -4.2
     */
    fun parseGraphicEq(text: String, id: String, name: String): FxPreset {
        val payload = if (text.contains("GraphicEQ:", ignoreCase = true)) {
            text.substringAfter("GraphicEQ:", "").trim()
        } else {
            text.trim()
        }

        val tokens = payload.split(";")
        val points = mutableListOf<Pair<Double, Double>>()

        for (token in tokens) {
            val part = token.trim()
            if (part.isEmpty()) continue
            val parts = part.split("\\s+".toRegex())
            if (parts.size >= 2) {
                val f = parts[0].toDoubleOrNull()
                val g = parts[1].toDoubleOrNull()
                if (f != null && g != null) {
                    points.add(f to g)
                }
            }
        }

        // Интерполируем точки в 10 стандартных полос ISO
        val g10 = DoubleArray(10)
        for (i in GraphicEqualizer.FREQS_10.indices) {
            val targetF = GraphicEqualizer.FREQS_10[i]
            g10[i] = interpolateGain(points, targetF).coerceIn(-24.0, 24.0)
        }

        // Создаем до 10 параметрических полос для точного воспроизведения
        val bands = mutableListOf<ParametricBand>()
        for (i in GraphicEqualizer.FREQS_10.indices) {
            val f = GraphicEqualizer.FREQS_10[i]
            val g = g10[i]
            if (abs(g) > 0.05) {
                bands.add(ParametricBand(FxFilterType.PEAKING, f, g, 1.414, true))
            }
        }

        return FxPreset(
            id = id,
            name = name,
            preampDb = 0.0,
            parametricBands = bands,
            graphic10Gains = g10
        )
    }

    private fun parseParametricLine(line: String): ParametricBand? {
        // Пример: "Filter 1: ON PK Fc 31.0 Hz Gain 5.8 dB Q 1.41"
        // или: "Filter 2: ON LSC Fc 105.0 Hz Gain 4.5 dB Q 0.71"
        val colonIdx = line.indexOf(':')
        val content = if (colonIdx >= 0) line.substring(colonIdx + 1).trim() else line.trim()
        val tokens = content.split("\\s+".toRegex())
        if (tokens.size < 4) return null

        var enabled = true
        var type = FxFilterType.PEAKING
        var freq = 1000.0
        var gain = 0.0
        var q = 1.0

        var i = 0
        while (i < tokens.size) {
            val t = tokens[i].uppercase()
            when (t) {
                "ON" -> enabled = true
                "OFF" -> enabled = false
                "PK", "PEAK" -> type = FxFilterType.PEAKING
                "LSC", "LS", "LOW_SHELF" -> type = FxFilterType.LOW_SHELF
                "HSC", "HS", "HIGH_SHELF" -> type = FxFilterType.HIGH_SHELF
                "LP", "LOW_PASS" -> type = FxFilterType.LOW_PASS
                "HP", "HIGH_PASS" -> type = FxFilterType.HIGH_PASS
                "BP", "BAND_PASS" -> type = FxFilterType.BAND_PASS
                "NOTCH" -> type = FxFilterType.NOTCH
                "FC" -> {
                    if (i + 1 < tokens.size) {
                        freq = tokens[i + 1].toDoubleOrNull() ?: freq
                        i++
                    }
                }
                "GAIN" -> {
                    if (i + 1 < tokens.size) {
                        gain = tokens[i + 1].toDoubleOrNull() ?: gain
                        i++
                    }
                }
                "Q" -> {
                    if (i + 1 < tokens.size) {
                        q = tokens[i + 1].toDoubleOrNull() ?: q
                        i++
                    }
                }
            }
            i++
        }

        return ParametricBand(
            type = type,
            frequencyHz = freq,
            gainDb = gain,
            q = q,
            enabled = enabled
        )
    }

    private fun parseSimpleGainList(text: String, id: String, name: String): FxPreset {
        val lines = text.lines()
        val g10 = DoubleArray(10)
        var idx = 0
        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            val parts = line.split(":", "=", " ")
            for (p in parts) {
                val num = p.trim().removeSuffix("dB").toDoubleOrNull()
                if (num != null && idx < 10) {
                    g10[idx++] = num.coerceIn(-24.0, 24.0)
                    break
                }
            }
        }
        return FxPreset(
            id = id,
            name = name,
            graphic10Gains = g10
        )
    }

    private fun interpolateGain(points: List<Pair<Double, Double>>, targetFreq: Double): Double {
        if (points.isEmpty()) return 0.0
        if (targetFreq <= points.first().first) return points.first().second
        if (targetFreq >= points.last().first) return points.last().second

        for (i in 0 until points.size - 1) {
            val (f0, g0) = points[i]
            val (f1, g1) = points[i + 1]
            if (targetFreq in f0..f1) {
                val ratio = (targetFreq - f0) / (f1 - f0)
                return g0 + ratio * (g1 - g0)
            }
        }
        return 0.0
    }
}
