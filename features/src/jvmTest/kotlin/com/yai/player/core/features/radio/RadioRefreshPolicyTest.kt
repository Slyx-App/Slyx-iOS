// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.features.radio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RadioRefreshPolicyTest {

    private val testConfig = RadioRefreshConfig(
        intervalMs = 24L * 3600_000L,        // 24 часа
        minIntervalMs = 5L * 60_000L,         // 5 минут
        initialBackoffMs = 30_000L,          // 30 секунд
        maxBackoffMs = 3600_000L,            // 1 час
        backoffMultiplier = 2.0,
    )

    @Test
    fun testInitialRefresh() {
        val state = RadioRefreshState()
        val nowMs = 1_000_000L

        val decision = RadioRefreshPolicy.shouldRefresh(state, nowMs, testConfig)
        assertTrue(decision is RadioRefreshDecision.Refresh)

        val refresh = decision as RadioRefreshDecision.Refresh
        assertNull(refresh.etag)
        assertNull(refresh.lastModified)
        assertTrue(refresh.conditionalHeaders.isEmpty())
    }

    @Test
    fun testSkipNotDue() {
        val nowMs = 10_000_000L
        val lastSuccess = nowMs - (10L * 3600_000L) // 10 часов назад (интервал 24ч)
        val state = RadioRefreshState(
            lastSuccessTimeMs = lastSuccess,
            lastAttemptTimeMs = lastSuccess,
            failureCount = 0,
        )

        val decision = RadioRefreshPolicy.shouldRefresh(state, nowMs, testConfig)
        assertTrue(decision is RadioRefreshDecision.SkipNotDue)

        val skip = decision as RadioRefreshDecision.SkipNotDue
        assertEquals(lastSuccess + testConfig.intervalMs, skip.nextRefreshTimeMs)
        assertEquals(14L * 3600_000L, skip.remainingMs)
    }

    @Test
    fun testRefreshDueWithConditionalHeaders() {
        val nowMs = 100_000_000L
        val lastSuccess = nowMs - (25L * 3600_000L) // 25 часов назад (> 24ч)
        val state = RadioRefreshState(
            lastSuccessTimeMs = lastSuccess,
            lastAttemptTimeMs = lastSuccess,
            failureCount = 0,
            etag = "\"abc-123\"",
            lastModified = "Wed, 19 Nov 2026 12:00:00 GMT",
        )

        val decision = RadioRefreshPolicy.shouldRefresh(state, nowMs, testConfig)
        assertTrue(decision is RadioRefreshDecision.Refresh)

        val refresh = decision as RadioRefreshDecision.Refresh
        assertEquals("\"abc-123\"", refresh.etag)
        assertEquals("Wed, 19 Nov 2026 12:00:00 GMT", refresh.lastModified)
        assertEquals("\"abc-123\"", refresh.conditionalHeaders["If-None-Match"])
        assertEquals("Wed, 19 Nov 2026 12:00:00 GMT", refresh.conditionalHeaders["If-Modified-Since"])
    }

    @Test
    fun testRateLimitEnforced() {
        val nowMs = 10_000_000L
        val lastAttempt = nowMs - (2L * 60_000L) // 2 минуты назад (< 5 мин)
        val state = RadioRefreshState(
            lastSuccessTimeMs = null, // успешных загрузок ещё не было: плановый срок не мешает повтору
            lastAttemptTimeMs = lastAttempt,
            failureCount = 0,
        )

        // Проверяем автоматический запрос
        val autoDecision = RadioRefreshPolicy.shouldRefresh(state, nowMs, testConfig, isManual = false)
        assertTrue(autoDecision is RadioRefreshDecision.SkipRateLimited)
        val autoWait = (autoDecision as RadioRefreshDecision.SkipRateLimited).waitMs
        assertEquals(3L * 60_000L, autoWait)

        // Проверяем ручной запрос пользователя (тоже не чаще раза в 5 минут для защиты сервера)
        val manualDecision = RadioRefreshPolicy.shouldRefresh(state, nowMs, testConfig, isManual = true)
        assertTrue(manualDecision is RadioRefreshDecision.SkipRateLimited)
    }

    @Test
    fun testExponentialBackoffOnFailures() {
        val config = testConfig
        assertEquals(30_000L, RadioRefreshPolicy.computeBackoffMs(1, config))
        assertEquals(60_000L, RadioRefreshPolicy.computeBackoffMs(2, config))
        assertEquals(120_000L, RadioRefreshPolicy.computeBackoffMs(3, config))
        assertEquals(240_000L, RadioRefreshPolicy.computeBackoffMs(4, config))
        assertEquals(config.maxBackoffMs, RadioRefreshPolicy.computeBackoffMs(10, config))

        val nowMs = 10_000_000L
        val lastAttempt = nowMs - 40_000L // 40 секунд назад
        // failureCount = 2 -> backoff 60 секунд. 40 сек < 60 сек -> SkipBackoff
        val state = RadioRefreshState(
            lastSuccessTimeMs = null, // успешных загрузок ещё не было: плановый срок не мешает повтору
            lastAttemptTimeMs = lastAttempt,
            failureCount = 2,
        )

        val quickConfig = testConfig.copy(minIntervalMs = 10_000L)
        val decision = RadioRefreshPolicy.shouldRefresh(state, nowMs, quickConfig)
        assertTrue(decision is RadioRefreshDecision.SkipBackoff)
        val skip = decision as RadioRefreshDecision.SkipBackoff
        assertEquals(2, skip.failureCount)
        assertEquals(20_000L, skip.waitMs)

        // Если прошло 65 секунд (> 60 сек backoff и > 5 мин minInterval: проверим с minInterval 30 сек)
        val laterMs = lastAttempt + 65_000L
        val retryDecision = RadioRefreshPolicy.shouldRefresh(state, laterMs, quickConfig)
        assertTrue(retryDecision is RadioRefreshDecision.Refresh)
    }

    @Test
    fun testStateTransitions() {
        val initial = RadioRefreshState()

        // 1. Успех
        val s1 = RadioRefreshPolicy.onSuccess(
            state = initial,
            nowMs = 1000L,
            newEtag = "\"etag-1\"",
            newLastModified = "Date-1",
        )
        assertEquals(1000L, s1.lastSuccessTimeMs)
        assertEquals(1000L, s1.lastAttemptTimeMs)
        assertEquals(0, s1.failureCount)
        assertEquals("\"etag-1\"", s1.etag)
        assertEquals("Date-1", s1.lastModified)

        // 2. Ошибка
        val s2 = RadioRefreshPolicy.onFailure(state = s1, nowMs = 2000L)
        assertEquals(1000L, s2.lastSuccessTimeMs) // сохраняется старый успех
        assertEquals(2000L, s2.lastAttemptTimeMs)
        assertEquals(1, s2.failureCount)
        assertEquals("\"etag-1\"", s2.etag)

        // 3. 304 Not Modified
        val s3 = RadioRefreshPolicy.onNotModified(state = s2, nowMs = 5000L)
        assertEquals(5000L, s3.lastSuccessTimeMs)
        assertEquals(5000L, s3.lastAttemptTimeMs)
        assertEquals(0, s3.failureCount)
        assertEquals("\"etag-1\"", s3.etag)
    }
}
