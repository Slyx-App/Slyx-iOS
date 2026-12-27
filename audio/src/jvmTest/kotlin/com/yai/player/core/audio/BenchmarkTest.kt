// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.audio

import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.lang.management.ManagementFactory

class BenchmarkTest {
    private fun music(rate: Int, seconds: Int): FloatArray {
        // «музыка»: бас, середина, верх и шум, разные в левом и правом канале
        val frames = rate * seconds
        val random = java.util.Random(3)
        val out = FloatArray(frames * 2)
        for (f in 0 until frames) {
            val t = f.toDouble() / rate
            val envelope = 0.6 + 0.4 * Math.sin(2 * Math.PI * 2.0 * t)
            val l = 0.5 * Math.sin(2 * Math.PI * 55.0 * t) + 0.3 * Math.sin(2 * Math.PI * 440.0 * t) + 0.1 * Math.sin(2 * Math.PI * 6000.0 * t)
            val r = 0.5 * Math.sin(2 * Math.PI * 55.0 * t) + 0.3 * Math.sin(2 * Math.PI * 554.0 * t) + 0.1 * Math.sin(2 * Math.PI * 7000.0 * t)
            out[f * 2] = (envelope * l + 0.05 * (random.nextDouble() - 0.5)).toFloat()
            out[f * 2 + 1] = (envelope * r + 0.05 * (random.nextDouble() - 0.5)).toFloat()
        }
        return out
    }

    private fun run(effect: AudioEffect, source: FloatArray, rate: Int, block: Int): Double {
        val buffer = FloatArray(block * 2)
        val frames = source.size / 2
        val start = System.nanoTime()
        var done = 0
        while (done + block <= frames) {
            System.arraycopy(source, done * 2, buffer, 0, block * 2)
            effect.process(buffer, block)
            done += block
        }
        return (System.nanoTime() - start) / 1e6
    }

    /** Цепочка «эквалайзер + компрессор + лимитер» на одной минуте стерео 48 кГц. Время попадает в отчёт. */
    @Test
    fun oneMinuteOfStereo48k() {
        val rate = 48000
        val source = music(rate, 60)

        fun chain(truePeak: Boolean): AudioChain {
            val eq = Equalizer().apply { applyPreset(EqPresets.ROCK) }
            val compressor = Compressor().apply { enabled = true; thresholdDb = -18.0; ratio = 3.0 }
            val limiter = Limiter(truePeak = truePeak)
            return AudioChain(eq, compressor, limiter).also { it.configure(rate, 2) }
        }

        // прогрев, чтобы виртуальная машина успела скомпилировать код
        run(chain(true), source, rate, 480)
        run(chain(false), source, rate, 480)

        val withTruePeak = run(chain(true), source, rate, 480)
        val plain = run(chain(false), source, rate, 480)
        val full = SoundEngine().apply {
            applyPreset(EqPresets.ROCK)
            bassBoost.amount = 0.5
            widener.width = 1.3
            compressor.enabled = true
            normalizer.enabled = true
            configure(rate, 2)
        }
        run(full, source, rate, 480)
        val fullMillis = run(full, source, rate, 480)

        println("AUDIO-REPORT benchmark, 60 s stereo 48 kHz, blocks of 10 ms:")
        println("AUDIO-REPORT   EQ(10 bands)+compressor+limiter(true peak): %.0f ms = %.0fx realtime".format(withTruePeak, 60000 / withTruePeak))
        println("AUDIO-REPORT   EQ(10 bands)+compressor+limiter(sample peak): %.0f ms = %.0fx realtime".format(plain, 60000 / plain))
        println("AUDIO-REPORT   full SoundEngine (all effects on): %.0f ms = %.0fx realtime".format(fullMillis, 60000 / fullMillis))
        // запас огромный: даже медленная приставка должна обрабатывать звук во много раз быстрее, чем он играет
        assertTrue("too slow: $withTruePeak ms", withTruePeak < 15000)
        assertTrue("too slow: $fullMillis ms", fullMillis < 20000)
    }

    /** В process() память не выделяется: проверяется счётчиком выделений потока. */
    @Test
    fun processDoesNotAllocate() {
        val bean = ManagementFactory.getThreadMXBean()
        assumeTrue(bean is com.sun.management.ThreadMXBean)
        val threads = bean as com.sun.management.ThreadMXBean
        assumeTrue(threads.isThreadAllocatedMemorySupported)

        val rate = 48000
        val engine = SoundEngine().apply {
            applyPreset(EqPresets.BASS_PLUS)
            bassBoost.amount = 0.7
            widener.width = 1.5
            balance.balance = 0.2
            compressor.enabled = true
            normalizer.enabled = true
            configure(rate, 2)
        }
        val meter = LoudnessMeter().apply { configure(rate, 2) }
        val source = music(rate, 2)
        val buffer = FloatArray(480 * 2)
        val presets = EqPresets.builtIn.toTypedArray()

        fun work(blocks: Int) {
            var offset = 0
            for (b in 0 until blocks) {
                System.arraycopy(source, offset, buffer, 0, buffer.size)
                offset += buffer.size
                if (offset + buffer.size > source.size) offset = 0
                engine.process(buffer, 480)
                meter.analyze(buffer, 480)
            }
        }
        work(3000) // прогрев
        // смена пресета готовится в «интерфейсном» коде (здесь память выделять можно), применяется в process
        engine.applyPreset(presets[4])
        val id = Thread.currentThread().id
        val before = threads.getThreadAllocatedBytes(id)
        work(6000) // минута звука, включая перекрёстный переход на новый пресет
        val allocated = threads.getThreadAllocatedBytes(id) - before
        println("AUDIO-REPORT allocations in process(): %d bytes over 6000 blocks (60 s of audio)".format(allocated))
        assertTrue("process() allocated $allocated bytes", allocated < 2048)
    }
}
