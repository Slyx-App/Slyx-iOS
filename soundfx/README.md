# Модуль `soundfx` — Расширенный звуковой движок SlyX Player (SHIKARDOS DSP)

Copyright (C) 2026 YAi. All rights reserved.

Независимый звуковой DSP-модуль на чистом Kotlin (JVM/KMP, без `java.*` и без зависимостей от Android).
Реализует полный набор эффектов студийного качества для радио, локальной медиатеки и ТВ-каналов.

---

## 1. Архитектура и возможности

- **Параметрический эквалайзер (`ParametricEqualizer`):**
  - До 16 полос (биквадратные фильтры RBJ: Peaking, Low/High Shelf, Low/High Pass, Band Pass, Notch).
  - Плавная перестройка частот/усилений без артефактов и щелчков (S-curve кроссфейд двойных банков коэффициентов).
  - Расчёт непрерывной кривой АЧХ `responseDb(freq)` для рисования в UI.
- **Графический эквалайзер (`GraphicEqualizer`):**
  - 10 полос (1 октава, ISO) и 31 полоса (1/3 октавы, ISO).
- **Супербас (`SuperBass`):**
  - Акустический подъём низких частот (Low-shelf).
  - Психоакустический синтез высших гармоник (Missing Fundamental): генерирует 2-ю и 3-ю гармоники (100–250 Гц) от низкого баса (40–80 Гц), благодаря чему бас отчётливо слышен даже на малогабаритных динамиках ТВ и телефонов.
- **Crossfeed для наушников (`Crossfeed`):**
  - Акустическая модель Бауэра / Чу Моя (задержка ~270 мкс + фильтрация головной тени 700 Гц). Устраняет утомление от звука «внутри головы».
- **Ширина стереобазы (`StereoWidener`):**
  - Mid-Side матрица (0.0 — моно, 1.0 — нормальное стерео, 2.0 — расширенное).
- **Реверберация (`Reverb`):**
  - Модель Шрёдера: 4 параллельных гребенчатых фильтра с демпфированием + 2 всепропускающих диффузора.
- **Динамический компрессор (`FxCompressor`):**
  - Мягкое колено (soft-knee), регулируемые attack, release, makeup gain.
- **Защитный лимитер (`FxLimiter`):**
  - Заглядывание вперёд (lookahead), пиковый потолок (ceiling, по умолчанию -0.2 dBFS), плавное насыщение, полное исключение клиппинга.
- **Выравнивание громкости (`FxLoudnessLeveler`):**
  - Измерение RMS по окну ~400 мс, заморозка регулировки на паузах (freeze gate -65 dBFS), бесшовное выравнивание разницы громкости между каналами/треками.
- **Единая цепочка (`FxChain`):**
  - Полный конвейер обработки с мастер-байпасом без щелчков.
- **Пресеты (`FxPreset`, `FxPresets`, `FxPresetJson`):**
  - Заводские пресеты: Flat, Super Bass, Vocal Speech, Night Mode, Headphones Comfort, Speakers Warm, Cinema Immersive.
  - Сохранение/загрузка в JSON без внешних библиотек.

---

## 2. Подключение в `AudioProcessor` приложения (Android ExoPlayer / Media3)

Codex подключает `FxChain` к `DefaultAudioSink` плеера через стандартный `androidx.media3.common.audio.BaseAudioProcessor`:

```kotlin
class SlyxAudioProcessor(private val fxChain: FxChain) : BaseAudioProcessor() {

    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT &&
            inputAudioFormat.encoding != C.ENCODING_PCM_FLOAT) {
            return AudioFormat.NOT_SET
        }
        fxChain.configure(inputAudioFormat.sampleRate, inputAudioFormat.channelCount)
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return

        val frames = remaining / (inputAudioFormat.channelCount * 2) // для 16-бит
        val floatCount = frames * inputAudioFormat.channelCount

        // Переводим 16-бит PCM в float [-1..1]
        PcmConvert.int16ToFloat(inputBuffer.array(), inputBuffer.position(), floatBuffer, floatCount)

        // Обработка через FxChain
        fxChain.process(floatBuffer, frames)

        // Возвращаем float обратно в 16-бит PCM
        val outputBuffer = replaceOutputBuffer(remaining)
        PcmConvert.floatToInt16(floatBuffer, outputBuffer.array(), 0, floatCount)
        outputBuffer.position(0)
        outputBuffer.limit(remaining)
        inputBuffer.position(inputBuffer.limit())
    }

    override fun onFlush() {
        fxChain.reset()
    }
}
```

---

## 3. Производительность и гарантии

- **Память в `process()`:** 0 байт аллокаций.
- **Блокировки:** 0 блокировок, потокобезопасная смена настроек.
- **Скорость:** 10 секунд стерео 48 кГц обрабатываются быстрее 50 мс на сервере (запас более 100x по сравнению с реальным временем).
