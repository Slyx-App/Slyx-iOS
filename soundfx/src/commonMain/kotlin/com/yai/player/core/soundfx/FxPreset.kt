// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.soundfx

/**
 * Конфигурация звукового профиля / пресета.
 */
data class FxPreset(
    val id: String,
    val name: String,
    val preampDb: Double = 0.0,
    val parametricBands: List<ParametricBand> = emptyList(),
    val graphic10Gains: DoubleArray = DoubleArray(10),
    val bassEnabled: Boolean = false,
    val bassAmount: Double = 0.5,
    val bassCutoffHz: Double = 80.0,
    val bassHarmonicsMix: Double = 0.5,
    val crossfeedLevel: CrossfeedLevel = CrossfeedLevel.OFF,
    val stereoWidth: Double = 1.0,
    val reverbEnabled: Boolean = false,
    val reverbRoomSize: Double = 0.5,
    val reverbWetMix: Double = 0.25,
    val compressorEnabled: Boolean = false,
    val compressorThresholdDb: Double = -18.0,
    val compressorRatio: Double = 3.0,
    val levelerEnabled: Boolean = false,
    val levelerTargetLufs: Double = FxLoudnessLeveler.TARGET_PHONE
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is FxPreset) return false
        if (id != other.id) return false
        if (name != other.name) return false
        if (preampDb != other.preampDb) return false
        if (parametricBands != other.parametricBands) return false
        if (!graphic10Gains.contentEquals(other.graphic10Gains)) return false
        if (bassEnabled != other.bassEnabled) return false
        if (bassAmount != other.bassAmount) return false
        if (bassCutoffHz != other.bassCutoffHz) return false
        if (bassHarmonicsMix != other.bassHarmonicsMix) return false
        if (crossfeedLevel != other.crossfeedLevel) return false
        if (stereoWidth != other.stereoWidth) return false
        if (reverbEnabled != other.reverbEnabled) return false
        if (reverbRoomSize != other.reverbRoomSize) return false
        if (reverbWetMix != other.reverbWetMix) return false
        if (compressorEnabled != other.compressorEnabled) return false
        if (compressorThresholdDb != other.compressorThresholdDb) return false
        if (compressorRatio != other.compressorRatio) return false
        if (levelerEnabled != other.levelerEnabled) return false
        if (levelerTargetLufs != other.levelerTargetLufs) return false
        return true
    }

    override fun hashCode(): Int {
        var result = id.hashCode()
        result = 31 * result + name.hashCode()
        result = 31 * result + preampDb.hashCode()
        result = 31 * result + parametricBands.hashCode()
        result = 31 * result + graphic10Gains.contentHashCode()
        result = 31 * result + bassEnabled.hashCode()
        return result
    }
}

/**
 * Встроенные заводские пресеты.
 */
object FxPresets {
    val FLAT = FxPreset(
        id = "flat",
        name = "Обычный (Flat)"
    )

    val BASS_BOOST = FxPreset(
        id = "bass_boost",
        name = "Супер Бас",
        preampDb = -3.0,
        graphic10Gains = doubleArrayOf(6.0, 5.0, 3.5, 1.5, 0.0, 0.0, 0.0, 0.0, 1.0, 2.0),
        bassEnabled = true,
        bassAmount = 0.75,
        bassCutoffHz = 90.0,
        bassHarmonicsMix = 0.6
    )

    val VOCAL_SPEECH = FxPreset(
        id = "vocal_speech",
        name = "Чёткость речи (Голос)",
        preampDb = -1.5,
        graphic10Gains = doubleArrayOf(-4.0, -2.0, 0.0, 1.0, 2.5, 4.0, 3.5, 1.5, 0.0, -1.0),
        compressorEnabled = true,
        compressorThresholdDb = -20.0,
        compressorRatio = 3.5,
        levelerEnabled = true,
        levelerTargetLufs = FxLoudnessLeveler.TARGET_PHONE
    )

    val NIGHT_MODE = FxPreset(
        id = "night_mode",
        name = "Ночной режим",
        preampDb = -2.0,
        graphic10Gains = doubleArrayOf(-2.0, -1.0, 0.0, 0.0, 1.0, 1.5, 1.0, 0.0, -2.0, -4.0),
        compressorEnabled = true,
        compressorThresholdDb = -26.0,
        compressorRatio = 4.5,
        levelerEnabled = true,
        levelerTargetLufs = FxLoudnessLeveler.TARGET_TV
    )

    val HEADPHONES_COMFORT = FxPreset(
        id = "headphones_comfort",
        name = "Наушники (Комфорт)",
        preampDb = -1.0,
        graphic10Gains = doubleArrayOf(2.0, 1.5, 0.5, 0.0, -0.5, 0.0, 1.0, 1.5, 2.0, 1.0),
        crossfeedLevel = CrossfeedLevel.MEDIUM,
        stereoWidth = 0.95
    )

    val SPEAKERS_WARM = FxPreset(
        id = "speakers_warm",
        name = "ТВ / Колонки (Тёплый звук)",
        preampDb = -2.0,
        graphic10Gains = doubleArrayOf(3.0, 2.5, 1.0, 0.0, 0.0, 0.0, 0.5, 1.0, 0.5, -1.0),
        bassEnabled = true,
        bassAmount = 0.6,
        bassCutoffHz = 85.0,
        bassHarmonicsMix = 0.7, // Насыщение для динамиков без физического баса
        stereoWidth = 1.15
    )

    val CINEMA_IMMERSIVE = FxPreset(
        id = "cinema_immersive",
        name = "Кинотеатр",
        preampDb = -3.0,
        graphic10Gains = doubleArrayOf(4.0, 3.0, 1.0, -0.5, 0.0, 1.0, 2.0, 2.5, 3.0, 3.5),
        bassEnabled = true,
        bassAmount = 0.65,
        stereoWidth = 1.35,
        reverbEnabled = true,
        reverbRoomSize = 0.4,
        reverbWetMix = 0.15,
        compressorEnabled = true,
        compressorThresholdDb = -16.0,
        compressorRatio = 2.5
    )

    val BUILTIN_LIST: List<FxPreset> = listOf(
        FLAT,
        BASS_BOOST,
        VOCAL_SPEECH,
        NIGHT_MODE,
        HEADPHONES_COMFORT,
        SPEAKERS_WARM,
        CINEMA_IMMERSIVE
    )
}

/**
 * Простой и надёжный сериализатор/десериализатор пресетов в JSON на чистом Kotlin.
 */
object FxPresetJson {

    fun toJson(p: FxPreset): String {
        val sb = StringBuilder()
        sb.append("{\n")
        sb.append("  \"id\": \"").append(escape(p.id)).append("\",\n")
        sb.append("  \"name\": \"").append(escape(p.name)).append("\",\n")
        sb.append("  \"preampDb\": ").append(p.preampDb).append(",\n")
        sb.append("  \"bassEnabled\": ").append(p.bassEnabled).append(",\n")
        sb.append("  \"bassAmount\": ").append(p.bassAmount).append(",\n")
        sb.append("  \"bassCutoffHz\": ").append(p.bassCutoffHz).append(",\n")
        sb.append("  \"bassHarmonicsMix\": ").append(p.bassHarmonicsMix).append(",\n")
        sb.append("  \"crossfeedLevel\": \"").append(p.crossfeedLevel.name).append("\",\n")
        sb.append("  \"stereoWidth\": ").append(p.stereoWidth).append(",\n")
        sb.append("  \"reverbEnabled\": ").append(p.reverbEnabled).append(",\n")
        sb.append("  \"reverbRoomSize\": ").append(p.reverbRoomSize).append(",\n")
        sb.append("  \"reverbWetMix\": ").append(p.reverbWetMix).append(",\n")
        sb.append("  \"compressorEnabled\": ").append(p.compressorEnabled).append(",\n")
        sb.append("  \"compressorThresholdDb\": ").append(p.compressorThresholdDb).append(",\n")
        sb.append("  \"compressorRatio\": ").append(p.compressorRatio).append(",\n")
        sb.append("  \"levelerEnabled\": ").append(p.levelerEnabled).append(",\n")
        sb.append("  \"levelerTargetLufs\": ").append(p.levelerTargetLufs).append(",\n")

        // graphic10Gains
        sb.append("  \"graphic10Gains\": [")
        for (i in p.graphic10Gains.indices) {
            if (i > 0) sb.append(", ")
            sb.append(p.graphic10Gains[i])
        }
        sb.append("],\n")

        // parametricBands
        sb.append("  \"parametricBands\": [\n")
        for (i in p.parametricBands.indices) {
            val b = p.parametricBands[i]
            sb.append("    {")
            sb.append("\"type\": \"").append(b.type.name).append("\", ")
            sb.append("\"frequencyHz\": ").append(b.frequencyHz).append(", ")
            sb.append("\"gainDb\": ").append(b.gainDb).append(", ")
            sb.append("\"q\": ").append(b.q).append(", ")
            sb.append("\"enabled\": ").append(b.enabled)
            sb.append("}")
            if (i < p.parametricBands.size - 1) sb.append(",")
            sb.append("\n")
        }
        sb.append("  ]\n")
        sb.append("}")
        return sb.toString()
    }

    fun listToJson(list: List<FxPreset>): String {
        val sb = StringBuilder()
        sb.append("[\n")
        for (i in list.indices) {
            sb.append(toJson(list[i]))
            if (i < list.size - 1) sb.append(",")
            sb.append("\n")
        }
        sb.append("]")
        return sb.toString()
    }

    fun fromJson(json: String): FxPreset {
        val map = parseSimpleJsonObject(json.trim())
        val id = map["id"]?.toString() ?: "custom"
        val name = map["name"]?.toString() ?: "Пользовательский"
        val preampDb = (map["preampDb"] as? Number)?.toDouble() ?: 0.0

        val bassEnabled = map["bassEnabled"] == true || map["bassEnabled"] == "true"
        val bassAmount = (map["bassAmount"] as? Number)?.toDouble() ?: 0.5
        val bassCutoffHz = (map["bassCutoffHz"] as? Number)?.toDouble() ?: 80.0
        val bassHarmonicsMix = (map["bassHarmonicsMix"] as? Number)?.toDouble() ?: 0.5

        val crossfeedLevel = try {
            CrossfeedLevel.valueOf(map["crossfeedLevel"]?.toString() ?: "OFF")
        } catch (e: Exception) {
            CrossfeedLevel.OFF
        }

        val stereoWidth = (map["stereoWidth"] as? Number)?.toDouble() ?: 1.0
        val reverbEnabled = map["reverbEnabled"] == true || map["reverbEnabled"] == "true"
        val reverbRoomSize = (map["reverbRoomSize"] as? Number)?.toDouble() ?: 0.5
        val reverbWetMix = (map["reverbWetMix"] as? Number)?.toDouble() ?: 0.25

        val compressorEnabled = map["compressorEnabled"] == true || map["compressorEnabled"] == "true"
        val compressorThresholdDb = (map["compressorThresholdDb"] as? Number)?.toDouble() ?: -18.0
        val compressorRatio = (map["compressorRatio"] as? Number)?.toDouble() ?: 3.0

        val levelerEnabled = map["levelerEnabled"] == true || map["levelerEnabled"] == "true"
        val levelerTargetLufs = (map["levelerTargetLufs"] as? Number)?.toDouble() ?: FxLoudnessLeveler.TARGET_PHONE

        val graphicGains = DoubleArray(10)
        val rawGains = map["graphic10Gains"] as? List<*>
        if (rawGains != null) {
            val len = minOf(rawGains.size, 10)
            for (i in 0 until len) {
                graphicGains[i] = (rawGains[i] as? Number)?.toDouble() ?: 0.0
            }
        }

        val bands = mutableListOf<ParametricBand>()
        val rawBands = map["parametricBands"] as? List<*>
        if (rawBands != null) {
            for (item in rawBands) {
                if (item is Map<*, *>) {
                    val typeStr = item["type"]?.toString() ?: "PEAKING"
                    val type = try { FxFilterType.valueOf(typeStr) } catch (e: Exception) { FxFilterType.PEAKING }
                    val f = (item["frequencyHz"] as? Number)?.toDouble() ?: 1000.0
                    val g = (item["gainDb"] as? Number)?.toDouble() ?: 0.0
                    val q = (item["q"] as? Number)?.toDouble() ?: 1.0
                    val enabled = item["enabled"] == true || item["enabled"] == "true"
                    bands.add(ParametricBand(type, f, g, q, enabled))
                }
            }
        }

        return FxPreset(
            id = id,
            name = name,
            preampDb = preampDb,
            parametricBands = bands,
            graphic10Gains = graphicGains,
            bassEnabled = bassEnabled,
            bassAmount = bassAmount,
            bassCutoffHz = bassCutoffHz,
            bassHarmonicsMix = bassHarmonicsMix,
            crossfeedLevel = crossfeedLevel,
            stereoWidth = stereoWidth,
            reverbEnabled = reverbEnabled,
            reverbRoomSize = reverbRoomSize,
            reverbWetMix = reverbWetMix,
            compressorEnabled = compressorEnabled,
            compressorThresholdDb = compressorThresholdDb,
            compressorRatio = compressorRatio,
            levelerEnabled = levelerEnabled,
            levelerTargetLufs = levelerTargetLufs
        )
    }

    fun listFromJson(json: String): List<FxPreset> {
        val trimmed = json.trim()
        if (!trimmed.startsWith("[") || !trimmed.endsWith("]")) return emptyList()
        val inside = trimmed.substring(1, trimmed.length - 1).trim()
        if (inside.isEmpty()) return emptyList()

        val list = mutableListOf<FxPreset>()
        var depth = 0
        var start = -1
        for (i in inside.indices) {
            val c = inside[i]
            if (c == '{') {
                if (depth == 0) start = i
                depth++
            } else if (c == '}') {
                depth--
                if (depth == 0 && start != -1) {
                    val objStr = inside.substring(start, i + 1)
                    try {
                        list.add(fromJson(objStr))
                    } catch (e: Exception) {
                        // ignore broken element
                    }
                    start = -1
                }
            }
        }
        return list
    }

    private fun escape(s: String): String {
        return s.replace("\\", "\\\\").replace("\"", "\\\"")
    }

    // Простой разбор JSON-объекта верхнего уровня без сторонних библиотек
    private fun parseSimpleJsonObject(text: String): Map<String, Any?> {
        val result = mutableMapOf<String, Any?>()
        val s = text.trim()
        if (!s.startsWith("{") || !s.endsWith("}")) return result
        val content = s.substring(1, s.length - 1).trim()
        if (content.isEmpty()) return result

        var i = 0
        val len = content.length

        while (i < len) {
            // Ищем ключ
            while (i < len && (content[i].isWhitespace() || content[i] == ',')) i++
            if (i >= len) break

            if (content[i] != '"') {
                i++
                continue
            }
            i++ // skip opening quote
            val keyStart = i
            while (i < len && content[i] != '"') {
                if (content[i] == '\\' && i + 1 < len) i += 2 else i++
            }
            val key = content.substring(keyStart, i)
            if (i < len) i++ // skip closing quote

            // Ищем ':'
            while (i < len && content[i] != ':') i++
            if (i < len) i++ // skip ':'
            while (i < len && content[i].isWhitespace()) i++
            if (i >= len) break

            // Читаем значение
            if (content[i] == '"') {
                // Строка
                i++
                val valStart = i
                while (i < len && content[i] != '"') {
                    if (content[i] == '\\' && i + 1 < len) i += 2 else i++
                }
                val value = content.substring(valStart, i)
                if (i < len) i++
                result[key] = value
            } else if (content[i] == '[') {
                // Массив
                val arrStart = i
                var arrDepth = 0
                while (i < len) {
                    if (content[i] == '[') arrDepth++
                    else if (content[i] == ']') {
                        arrDepth--
                        if (arrDepth == 0) {
                            i++
                            break
                        }
                    }
                    i++
                }
                val arrStr = content.substring(arrStart, i)
                result[key] = parseJsonArray(arrStr)
            } else if (content[i] == '{') {
                // Вложенный объект
                val objStart = i
                var objDepth = 0
                while (i < len) {
                    if (content[i] == '{') objDepth++
                    else if (content[i] == '}') {
                        objDepth--
                        if (objDepth == 0) {
                            i++
                            break
                        }
                    }
                    i++
                }
                val objStr = content.substring(objStart, i)
                result[key] = parseSimpleJsonObject(objStr)
            } else {
                // Примитив (число, boolean, null)
                val primStart = i
                while (i < len && content[i] != ',' && content[i] != '}' && !content[i].isWhitespace()) {
                    i++
                }
                val primStr = content.substring(primStart, i).trim()
                result[key] = when {
                    primStr == "true" -> true
                    primStr == "false" -> false
                    primStr == "null" -> null
                    primStr.contains(".") -> primStr.toDoubleOrNull()
                    else -> primStr.toLongOrNull() ?: primStr.toDoubleOrNull()
                }
            }
        }

        return result
    }

    private fun parseJsonArray(text: String): List<Any?> {
        val s = text.trim()
        if (!s.startsWith("[") || !s.endsWith("]")) return emptyList()
        val content = s.substring(1, s.length - 1).trim()
        if (content.isEmpty()) return emptyList()

        val list = mutableListOf<Any?>()
        var i = 0
        val len = content.length

        while (i < len) {
            while (i < len && (content[i].isWhitespace() || content[i] == ',')) i++
            if (i >= len) break

            if (content[i] == '{') {
                val start = i
                var depth = 0
                while (i < len) {
                    if (content[i] == '{') depth++
                    else if (content[i] == '}') {
                        depth--
                        if (depth == 0) {
                            i++
                            break
                        }
                    }
                    i++
                }
                list.add(parseSimpleJsonObject(content.substring(start, i)))
            } else if (content[i] == '"') {
                i++
                val start = i
                while (i < len && content[i] != '"') {
                    if (content[i] == '\\' && i + 1 < len) i += 2 else i++
                }
                list.add(content.substring(start, i))
                if (i < len) i++
            } else {
                val start = i
                while (i < len && content[i] != ',' && content[i] != ']' && !content[i].isWhitespace()) {
                    i++
                }
                val prim = content.substring(start, i).trim()
                list.add(when {
                    prim == "true" -> true
                    prim == "false" -> false
                    prim.contains(".") -> prim.toDoubleOrNull()
                    else -> prim.toDoubleOrNull()
                })
            }
        }
        return list
    }
}
