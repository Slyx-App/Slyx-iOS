// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.common

import com.yai.player.core.model.HttpStatusException
import com.yai.player.core.model.ProtocolException
import com.yai.player.core.model.SourceException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Сеть недоступна или соединение оборвалось, и повторы не помогли. */
class NetworkException(message: String, cause: Throwable? = null) : SourceException(message, cause)

/** Не даёт открыть к одному серверу больше [maxPerHost] запросов одновременно. */
class HostLimiter(private val maxPerHost: Int = 4) {
    init {
        require(maxPerHost > 0) { "maxPerHost must be positive" }
    }

    private val semaphores = ConcurrentHashMap<String, Semaphore>()

    suspend fun <T> withPermit(host: String, block: suspend () -> T): T =
        semaphores.getOrPut(host.lowercase()) { Semaphore(maxPerHost) }.withPermit { block() }
}

/**
 * Человек ждёт ответа прямо сейчас (открывает канал): такой запрос не стоит в очереди за страницами каталога,
 * который в это время обновляется в фоне. Включается через withContext(UrgentRequest).
 */
object UrgentRequest : kotlin.coroutines.AbstractCoroutineContextElement(Key) {
    object Key : kotlin.coroutines.CoroutineContext.Key<UrgentRequest>
}

/** Когда и с какой паузой повторять запрос. */
data class RetryPolicy(
    /** Всего попыток, включая первую. */
    val maxAttempts: Int = 3,
    val baseDelayMillis: Long = 500,
    val maxDelayMillis: Long = 10_000,
    val retryStatuses: Set<Int> = setOf(429, 500, 502, 503, 504),
) {
    /** Пауза перед следующей попыткой: Retry-After сервера либо удвоение базовой паузы. */
    fun delayMillis(attempt: Int, retryAfterSeconds: Long? = null): Long {
        if (retryAfterSeconds != null && retryAfterSeconds >= 0) {
            return (retryAfterSeconds * 1000).coerceAtMost(maxDelayMillis)
        }
        val shift = (attempt - 1).coerceIn(0, 20)
        return (baseDelayMillis shl shift).coerceIn(0, maxDelayMillis)
    }

    companion object {
        val NONE = RetryPolicy(maxAttempts = 1)
    }
}

/**
 * Общий HTTP-слой: ограничение параллельных запросов к одному серверу,
 * повтор при 429/5xx/обрыве и отмена запроса вместе с корутиной.
 */
class HttpEngine(
    val client: OkHttpClient = defaultClient(),
    private val limiter: HostLimiter = HostLimiter(),
    private val retry: RetryPolicy = RetryPolicy(),
    private val sleeper: suspend (Long) -> Unit = { delay(it) },
) {
    /**
     * Выполняет запрос и отдаёт успешный ответ в [read].
     * [read] вызывается заново при повторе, поэтому должен собирать результат с нуля.
     */
    suspend fun <T> call(request: Request, read: (Response) -> T): T {
        val hostKey = request.url.host + ":" + request.url.port
        val urgent = kotlin.coroutines.coroutineContext[UrgentRequest.Key] != null
        suspend fun run(): T {
            var attempt = 1
            var result: Result<T>? = null
            while (result == null) {
                var retryAfter: Long? = null
                val failure: Exception = try {
                    result = Result.success(once(request, read))
                    continue
                } catch (e: CancellationException) {
                    throw e
                } catch (e: RetryableStatus) {
                    retryAfter = e.retryAfterSeconds
                    HttpStatusException(e.code, request.url.redact())
                } catch (e: IOException) {
                    NetworkException("Network error: ${e.message ?: e.javaClass.simpleName}", e)
                }
                if (attempt >= retry.maxAttempts) throw failure
                sleeper(retry.delayMillis(attempt, retryAfter))
                attempt++
            }
            return result.getOrThrow()
        }
        return if (urgent) run() else limiter.withPermit(hostKey) { run() }
    }

    suspend fun text(url: String, headers: Map<String, String> = emptyMap()): String =
        call(get(url, headers)) { it.body?.string().orEmpty() }

    suspend fun bytes(url: String, headers: Map<String, String> = emptyMap()): ByteArray =
        call(get(url, headers)) { it.body?.bytes() ?: ByteArray(0) }

    /**
     * Потоковое чтение JSON-ответа: документ разбирается по мере поступления и целиком в память не попадает.
     * Как и в [call], [read] вызывается заново при повторе запроса и должен собирать результат с нуля.
     */
    suspend fun <T> json(url: String, headers: Map<String, String> = emptyMap(), read: (JsonStreamReader) -> T): T =
        call(get(url, headers)) { response ->
            val body = response.body ?: throw ProtocolException("Empty response instead of JSON")
            body.charStream().use { chars ->
                val reader = JsonStreamReader(CharSource { buffer, offset, length -> chars.read(buffer, offset, length) })
                if (reader.peek() == JsonStreamReader.Token.END) throw ProtocolException("Empty response instead of JSON")
                read(reader)
            }
        }

    private suspend fun <T> once(request: Request, read: (Response) -> T): T =
        suspendCancellableCoroutine { cont ->
            val call = client.newCall(request)
            cont.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (cont.isActive) cont.resumeWithException(e)
                }

                override fun onResponse(call: Call, response: Response) {
                    val outcome = response.use { r ->
                        runCatching {
                            when {
                                r.code in retry.retryStatuses ->
                                    throw RetryableStatus(r.code, r.header("Retry-After")?.trim()?.toLongOrNull())
                                !r.isSuccessful -> throw HttpStatusException(r.code, request.url.redact())
                                else -> read(r)
                            }
                        }
                    }
                    if (cont.isActive) {
                        outcome.fold({ cont.resume(it) }, { cont.resumeWithException(it) })
                    }
                }
            })
        }

    private class RetryableStatus(val code: Int, val retryAfterSeconds: Long?) : IOException("HTTP $code")

    companion object {
        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)
            .build()

        /** GET-запрос; неверный адрес превращается в [SourceException]. */
        fun get(url: String, headers: Map<String, String> = emptyMap()): Request {
            val builder = try {
                Request.Builder().url(url.trim())
            } catch (e: IllegalArgumentException) {
                throw SourceException("Invalid URL: $url", e)
            }
            for ((k, v) in headers) {
                try {
                    builder.header(k, v)
                } catch (e: IllegalArgumentException) {
                    // Заголовок с недопустимыми символами пропускаем, запрос всё равно отправляем.
                }
            }
            return builder.get().build()
        }

        /** Адрес без строки запроса: в ней бывают логин и пароль, им не место в тексте ошибки. */
        private fun okhttp3.HttpUrl.redact(): String = newBuilder().query(null).build().toString()
    }
}
