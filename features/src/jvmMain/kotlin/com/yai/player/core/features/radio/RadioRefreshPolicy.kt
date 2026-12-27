// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.features.radio

/**
 * Состояние синхронизации плейлиста.
 */
data class RadioRefreshState(
    /** Время последнего успешного получения плейлиста (в миллисекундах). */
    val lastSuccessTimeMs: Long? = null,
    /** Время последней попытки обновления (в миллисекундах), успешной или нет. */
    val lastAttemptTimeMs: Long? = null,
    /** Число последовательных ошибок обновления. */
    val failureCount: Int = 0,
    /** ETag-заголовок сервера из последнего успешного ответа. */
    val etag: String? = null,
    /** Last-Modified заголовок сервера из последнего успешного ответа. */
    val lastModified: String? = null,
)

/**
 * Настройки политики периодического обновления радио-плейлиста.
 */
data class RadioRefreshConfig(
    /** Плановый интервал обновления свежего плейлиста (по умолчанию 24 часа). */
    val intervalMs: Long = 24L * 3600_000L,
    /** Минимальный интервал между запросами к серверу («не чаще раза в N минут», по умолчанию 5 минут). */
    val minIntervalMs: Long = 5L * 60_000L,
    /** Начальная пауза повтора при первой ошибке (по умолчанию 30 секунд). */
    val initialBackoffMs: Long = 30_000L,
    /** Максимальная пауза повтора при частых ошибках (по умолчанию 1 час). */
    val maxBackoffMs: Long = 3600_000L,
    /** Множитель экспоненциального роста паузы (по умолчанию 2.0). */
    val backoffMultiplier: Double = 2.0,
)

/**
 * Решение о необходимости обновления плейлиста в момент времени [nowMs].
 */
sealed interface RadioRefreshDecision {
    /** Требуется отправить HTTP-запрос на обновление плейлиста. */
    data class Refresh(
        val etag: String?,
        val lastModified: String?,
        val conditionalHeaders: Map<String, String>,
    ) : RadioRefreshDecision

    /** Плейлист ещё свежий, плановое обновление ещё не наступило. */
    data class SkipNotDue(
        val nextRefreshTimeMs: Long,
        val remainingMs: Long,
    ) : RadioRefreshDecision

    /** Запрос отклонён защитой от спама («не чаще раза в N минут»). */
    data class SkipRateLimited(
        val nextAllowedTimeMs: Long,
        val waitMs: Long,
    ) : RadioRefreshDecision

    /** Ожидание перед повторной попыткой после ошибки (экспоненциальная пауза). */
    data class SkipBackoff(
        val failureCount: Int,
        val nextRetryTimeMs: Long,
        val waitMs: Long,
    ) : RadioRefreshDecision
}

/**
 * Чистая логика определения момента и условий обновления радио-плейлиста.
 * Не обращается к системным часам и сети; все входные времена передаются аргументами.
 */
object RadioRefreshPolicy {

    /**
     * Вычисляет решение о необходимости обновления плейлиста.
     *
     * @param state текущее сохраненное состояние обновлений.
     * @param nowMs текущая временная метка в миллисекундах.
     * @param config параметры таймингов и ограничений.
     * @param isManual true, если пользователь нажал кнопку «Обновить» вручную.
     */
    fun shouldRefresh(
        state: RadioRefreshState,
        nowMs: Long,
        config: RadioRefreshConfig = RadioRefreshConfig(),
        isManual: Boolean = false,
    ): RadioRefreshDecision {
        val lastAttempt = state.lastAttemptTimeMs

        // 1. Защита от спама: «не чаще раза в N минут» между любыми попытками
        if (lastAttempt != null) {
            val elapsedSinceAttempt = nowMs - lastAttempt
            if (elapsedSinceAttempt < config.minIntervalMs) {
                val waitMs = config.minIntervalMs - elapsedSinceAttempt
                return RadioRefreshDecision.SkipRateLimited(
                    nextAllowedTimeMs = lastAttempt + config.minIntervalMs,
                    waitMs = waitMs,
                )
            }
        }

        // 2. Если прошлый запрос завершился ошибкой и это автоматический запрос — соблюдаем экспоненциальную паузу
        if (!isManual && state.failureCount > 0) {
            val backoffMs = computeBackoffMs(state.failureCount, config)
            val elapsedSinceAttempt = if (lastAttempt != null) nowMs - lastAttempt else Long.MAX_VALUE
            if (elapsedSinceAttempt < backoffMs) {
                val waitMs = backoffMs - elapsedSinceAttempt
                return RadioRefreshDecision.SkipBackoff(
                    failureCount = state.failureCount,
                    nextRetryTimeMs = (lastAttempt ?: nowMs) + backoffMs,
                    waitMs = waitMs,
                )
            }
        }

        // 3. Для автоматического обновления проверяем, наступил ли плановый срок (intervalMs)
        if (!isManual && state.lastSuccessTimeMs != null) {
            val elapsedSinceSuccess = nowMs - state.lastSuccessTimeMs
            if (elapsedSinceSuccess < config.intervalMs) {
                val remainingMs = config.intervalMs - elapsedSinceSuccess
                return RadioRefreshDecision.SkipNotDue(
                    nextRefreshTimeMs = state.lastSuccessTimeMs + config.intervalMs,
                    remainingMs = remainingMs,
                )
            }
        }

        // 4. Пора выполнять обновление — формируем условные заголовки
        val headers = buildConditionalHeaders(state.etag, state.lastModified)
        return RadioRefreshDecision.Refresh(
            etag = state.etag,
            lastModified = state.lastModified,
            conditionalHeaders = headers,
        )
    }

    /**
     * Вычисляет длительность паузы при ошибках по формуле экспоненциального отката.
     */
    fun computeBackoffMs(failureCount: Int, config: RadioRefreshConfig = RadioRefreshConfig()): Long {
        if (failureCount <= 0) return 0L
        val exponent = (failureCount - 1).coerceAtMost(30)
        var factor = 1.0
        for (i in 0 until exponent) {
            factor *= config.backoffMultiplier
            if (factor * config.initialBackoffMs > config.maxBackoffMs) {
                return config.maxBackoffMs
            }
        }
        val backoff = (config.initialBackoffMs * factor).toLong()
        return minOf(config.maxBackoffMs, maxOf(config.initialBackoffMs, backoff))
    }

    /**
     * Формирует HTTP-заголовки If-None-Match и If-Modified-Since.
     */
    fun buildConditionalHeaders(etag: String?, lastModified: String?): Map<String, String> {
        val headers = LinkedHashMap<String, String>()
        if (!etag.isNullOrBlank()) {
            headers["If-None-Match"] = etag.trim()
        }
        if (!lastModified.isNullOrBlank()) {
            headers["If-Modified-Since"] = lastModified.trim()
        }
        return headers
    }

    /**
     * Обрабатывает успешный ответ сервера с новым плейлистом (HTTP 200 OK).
     */
    fun onSuccess(
        state: RadioRefreshState,
        nowMs: Long,
        newEtag: String? = null,
        newLastModified: String? = null,
    ): RadioRefreshState = state.copy(
        lastSuccessTimeMs = nowMs,
        lastAttemptTimeMs = nowMs,
        failureCount = 0,
        etag = newEtag?.trim()?.ifBlank { null } ?: state.etag,
        lastModified = newLastModified?.trim()?.ifBlank { null } ?: state.lastModified,
    )

    /**
     * Обрабатывает ответ сервера «контент не изменился» (HTTP 304 Not Modified).
     */
    fun onNotModified(
        state: RadioRefreshState,
        nowMs: Long,
    ): RadioRefreshState = state.copy(
        lastSuccessTimeMs = nowMs,
        lastAttemptTimeMs = nowMs,
        failureCount = 0,
    )

    /**
     * Обрабатывает сбой обновления (сетевая ошибка, таймаут, 5xx).
     */
    fun onFailure(
        state: RadioRefreshState,
        nowMs: Long,
    ): RadioRefreshState = state.copy(
        lastAttemptTimeMs = nowMs,
        failureCount = state.failureCount + 1,
    )
}
