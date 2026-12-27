// Copyright (C) 2026 YAi. All rights reserved.
package com.yai.player.core.xmltv

import com.yai.player.core.common.HttpEngine
import com.yai.player.core.model.Channel
import com.yai.player.core.model.EpgProvider
import com.yai.player.core.model.Programme
import com.yai.player.core.model.ProtocolException
import java.io.InputStream
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * Телепрограмма XMLTV: загрузка из потока или по ссылке и выдача передач для канала.
 * Сами данные лежат в [EpgStorage]; по умолчанию это плотное хранилище в памяти ([CompactEpgStorage]).
 *
 * @param shiftMillis общий сдвиг времени всей программы
 * @param defaultZone пояс для времён, записанных в файле без пояса
 * @param storageFactory создаёт хранилище (основное и временное на время загрузки по сети)
 */
class XmltvEpgStore(
    private val shiftMillis: Long = 0,
    private val defaultZone: ZoneId = ZoneOffset.UTC,
    private val storageFactory: () -> EpgStorage = { CompactEpgStorage() },
) : EpgProvider {
    private val lock = Any()
    private val storage: EpgStorage = storageFactory()
    private var matcher: EpgChannelMatcher? = null

    /**
     * Читает XMLTV (обычный или .gz) и добавляет его к уже загруженному.
     *
     * @param fromMillis, toMillis хранить только передачи, пересекающие этот промежуток (экономит память)
     * @param channelIds хранить только эти каналы телепрограммы; null — все
     */
    fun load(
        input: InputStream,
        fromMillis: Long? = null,
        toMillis: Long? = null,
        channelIds: Set<String>? = null,
    ): XmltvStats = synchronized(lock) {
        val stats = parseInto(storage, input, fromMillis, toMillis, channelIds)
        storage.commit()
        matcher = null
        stats
    }

    private fun parseInto(target: EpgStorage, input: InputStream, fromMillis: Long?, toMillis: Long?, channelIds: Set<String>?): XmltvStats =
        XmltvParser.parse(
            input, shiftMillis, defaultZone,
            onChannel = { target.putChannel(it) },
            onProgramme = { p ->
                val keep = (channelIds == null || p.channelId in channelIds) &&
                    (toMillis == null || p.startMillis < toMillis) &&
                    (fromMillis == null || (p.stopMillis ?: Long.MAX_VALUE) > fromMillis)
                if (keep) target.putProgramme(p)
            },
        )

    /** Скачивает телепрограмму по ссылке потоком и загружает её. */
    suspend fun download(
        engine: HttpEngine,
        url: String,
        headers: Map<String, String> = emptyMap(),
        fromMillis: Long? = null,
        toMillis: Long? = null,
        channelIds: Set<String>? = null,
    ): XmltvStats {
        // разбор идёт во временное хранилище: при обрыве и повторе запроса частичные данные не остаются
        val (temp, stats) = engine.call(HttpEngine.get(url, headers)) { response ->
            val body = response.body ?: throw ProtocolException("Empty EPG response")
            val fresh = storageFactory()
            val parsed = parseInto(fresh, body.byteStream(), fromMillis, toMillis, channelIds)
            fresh.commit()
            fresh to parsed
        }
        if (stats.channels == 0 && stats.programmes == 0) throw ProtocolException("No XMLTV data found at the EPG address")
        synchronized(lock) {
            for (c in temp.channels()) storage.putChannel(c)
            // перенос по одному каналу: одновременно в виде объектов существует программа только одного канала
            for (id in temp.channelIds()) {
                for (p in temp.programmes(id, null, null)) storage.putProgramme(p)
            }
            storage.commit()
            matcher = null
        }
        return stats
    }

    fun clear() = synchronized(lock) {
        storage.clear()
        matcher = null
    }

    fun channels(): List<XmltvChannel> = synchronized(lock) { storage.channels() }

    fun programmeCount(): Int = synchronized(lock) { storage.programmeCount() }

    /** id канала в телепрограмме для канала источника (по tvg-id, затем по названию). */
    fun matchChannel(channel: Channel): String? = synchronized(lock) {
        val m = matcher ?: run {
            val known = storage.channels()
            val knownIds = known.mapTo(HashSet()) { it.id }
            EpgChannelMatcher(known + storage.channelIds().filter { it !in knownIds }.map { XmltvChannel(it, emptyList()) })
        }.also { matcher = it }
        m.match(channel)
    }

    /** Передачи канала, пересекающие промежуток; учитывается сдвиг канала (tvg-shift). */
    override suspend fun programmes(channel: Channel, fromMillis: Long?, toMillis: Long?): List<Programme> =
        programmesNow(channel, fromMillis, toMillis)

    fun programmesNow(channel: Channel, fromMillis: Long? = null, toMillis: Long? = null): List<Programme> {
        val epgId = matchChannel(channel) ?: return emptyList()
        val shift = channel.epgShiftMinutes * 60_000L
        val list = synchronized(lock) { storage.programmes(epgId, fromMillis?.minus(shift), toMillis?.minus(shift)) }
        return list.map { p ->
            Programme(channel.id, p.title, p.startMillis + shift, (p.stopMillis ?: p.startMillis) + shift, p.description, p.category, p.icon)
        }
    }

    /** Передача, идущая в указанный момент. */
    fun current(channel: Channel, nowMillis: Long): Programme? =
        programmesNow(channel, nowMillis, nowMillis + 1).firstOrNull()
}
