// Copyright (C) 2026 YAi. All rights reserved.
import Foundation
import SQLite3

/// Локальный каталог. Запись идёт пачками в фоне, чтобы большой плейлист не держал главный поток.
final class CatalogStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "app.slyx.catalog")

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("slyx-catalog.sqlite").path
        sqlite3_open(path, &db)
        exec("PRAGMA journal_mode=WAL;")
        exec("""
        CREATE TABLE IF NOT EXISTS channels (
            profile TEXT, id TEXT, name TEXT, grp TEXT, url TEXT, logo TEXT, tvg TEXT,
            catchup INTEGER, favorite INTEGER, hidden INTEGER, locked INTEGER,
            PRIMARY KEY (profile, id)
        );
        """)
        var columns: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT archiveKind FROM channels LIMIT 0;", -1, &columns, nil) != SQLITE_OK {
            exec("ALTER TABLE channels ADD COLUMN archiveKind TEXT;")
            exec("ALTER TABLE channels ADD COLUMN archiveTemplate TEXT;")
            exec("ALTER TABLE channels ADD COLUMN archiveDays INTEGER;")
        }
        sqlite3_finalize(columns)
        exec("""
        CREATE TABLE IF NOT EXISTS movies (
            profile TEXT, id TEXT, name TEXT, grp TEXT, url TEXT, poster TEXT, plot TEXT,
            series INTEGER, watched INTEGER, position REAL,
            PRIMARY KEY (profile, id)
        );
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS programmes (
            id TEXT PRIMARY KEY, channel TEXT, title TEXT, start REAL, stop REAL, detail TEXT
        );
        """)
    }

    deinit { sqlite3_close(db) }

    func clearGuide(ids: [String]) {
        queue.async { [self] in
            exec("BEGIN IMMEDIATE;")
            for id in ids { run("DELETE FROM programmes WHERE id = ?;", [id]) }
            exec("COMMIT;")
        }
    }

    func updateFlags(profile: String, channel: ChannelItem) {
        queue.async { [self] in
            run("UPDATE channels SET favorite = ?, hidden = ?, locked = ? WHERE profile = ? AND id = ?;",
                [channel.favorite ? "1" : "0", channel.hidden ? "1" : "0", channel.locked ? "1" : "0", profile, channel.id])
        }
    }

    func watched(profile: String, id: String) {
        queue.async { [self] in run("UPDATE movies SET watched = 1 WHERE profile = ? AND id = ?;", [profile, id]) }
    }

    func delete(profile: String, prefix: String) {
        queue.async { [self] in
            exec("BEGIN IMMEDIATE;")
            run("DELETE FROM channels WHERE profile = ? AND instr(id, ?) = 1;", [profile, prefix])
            run("DELETE FROM movies WHERE profile = ? AND instr(id, ?) = 1;", [profile, prefix])
            run("DELETE FROM programmes WHERE instr(channel, ?) = 1;", [prefix])
            exec("COMMIT;")
        }
    }

    func replace(profile: String, channels: [ChannelItem], movies: [MovieItem]) {
        queue.sync {
            exec("BEGIN IMMEDIATE;")
            run("DELETE FROM channels WHERE profile = ?;", [profile])
            run("DELETE FROM movies WHERE profile = ?;", [profile])
            insertChannels(profile, channels)
            insertMovies(profile, movies)
            exec("COMMIT;")
        }
    }

    func replaceProgrammes(_ items: [ProgrammeItem], keepDays: Int) {
        queue.sync {
            let cutoff = Date().timeIntervalSince1970 - Double(max(keepDays, 1)) * 86400
            exec("BEGIN IMMEDIATE;")
            exec("DELETE FROM programmes;")
            insertProgrammes(items.filter { $0.stop >= cutoff })
            exec("COMMIT;")
        }
    }

    func channels(profile: String) -> [ChannelItem] {
        queue.sync { readChannels(profile) }
    }

    func movies(profile: String) -> [MovieItem] {
        queue.sync { readMovies(profile) }
    }

    func programmes() -> [ProgrammeItem] {
        queue.sync { readProgrammes() }
    }

    func profilesWithCatalog() -> [String] {
        queue.sync {
            var ids: [String] = []
            var stmt: OpaquePointer?
            sqlite3_prepare_v2(db, "SELECT DISTINCT profile FROM channels UNION SELECT DISTINCT profile FROM movies;", -1, &stmt, nil)
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let c = sqlite3_column_text(stmt, 0) { ids.append(String(cString: c)) }
            }
            sqlite3_finalize(stmt)
            return ids
        }
    }

    private func insertChannels(_ profile: String, _ items: [ChannelItem]) {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO channels VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?);", -1, &stmt, nil)
        for (index, item) in items.enumerated() {
            bind(stmt, 1, profile)
            bind(stmt, 2, item.id)
            bind(stmt, 3, item.name)
            bind(stmt, 4, item.group)
            bind(stmt, 5, item.url)
            bind(stmt, 6, item.logo)
            bind(stmt, 7, item.tvgId)
            sqlite3_bind_int(stmt, 8, item.catchup ? 1 : 0)
            sqlite3_bind_int(stmt, 9, item.favorite ? 1 : 0)
            sqlite3_bind_int(stmt, 10, item.hidden ? 1 : 0)
            sqlite3_bind_int(stmt, 11, item.locked ? 1 : 0)
            bind(stmt, 12, item.archiveKind ?? "")
            bind(stmt, 13, item.archiveTemplate ?? "")
            sqlite3_bind_int(stmt, 14, Int32(clamping: item.archiveDays ?? 0))
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
            if index % 500 == 499 { /* пачка уже внутри одной транзакции */ }
        }
        sqlite3_finalize(stmt)
    }

    private func insertMovies(_ profile: String, _ items: [MovieItem]) {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO movies VALUES (?,?,?,?,?,?,?,?,?,?);", -1, &stmt, nil)
        for item in items {
            bind(stmt, 1, profile)
            bind(stmt, 2, item.id)
            bind(stmt, 3, item.name)
            bind(stmt, 4, item.group)
            bind(stmt, 5, item.url)
            bind(stmt, 6, item.poster)
            bind(stmt, 7, item.plot)
            sqlite3_bind_int(stmt, 8, item.series ? 1 : 0)
            sqlite3_bind_int(stmt, 9, item.watched ? 1 : 0)
            sqlite3_bind_double(stmt, 10, item.position)
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
        }
        sqlite3_finalize(stmt)
    }

    private func insertProgrammes(_ items: [ProgrammeItem]) {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO programmes VALUES (?,?,?,?,?,?);", -1, &stmt, nil)
        for item in items {
            bind(stmt, 1, item.id)
            bind(stmt, 2, item.channelId)
            bind(stmt, 3, item.title)
            sqlite3_bind_double(stmt, 4, item.start)
            sqlite3_bind_double(stmt, 5, item.stop)
            bind(stmt, 6, item.detail)
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
        }
        sqlite3_finalize(stmt)
    }

    private func readChannels(_ profile: String) -> [ChannelItem] {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT id, name, grp, url, logo, tvg, catchup, favorite, hidden, locked, archiveKind, archiveTemplate, archiveDays FROM channels WHERE profile = ?;", -1, &stmt, nil)
        bind(stmt, 1, profile)
        var out: [ChannelItem] = []
        out.reserveCapacity(1024)
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(ChannelItem(
                id: text(stmt, 0), name: text(stmt, 1), group: text(stmt, 2), url: text(stmt, 3),
                logo: text(stmt, 4), tvgId: text(stmt, 5),
                catchup: sqlite3_column_int(stmt, 6) == 1,
                favorite: sqlite3_column_int(stmt, 7) == 1,
                hidden: sqlite3_column_int(stmt, 8) == 1,
                locked: sqlite3_column_int(stmt, 9) == 1,
                archiveKind: text(stmt, 10), archiveTemplate: text(stmt, 11), archiveDays: Int(sqlite3_column_int(stmt, 12))
            ))
        }
        sqlite3_finalize(stmt)
        return out
    }

    private func readMovies(_ profile: String) -> [MovieItem] {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT id, name, grp, url, poster, plot, series, watched, position FROM movies WHERE profile = ?;", -1, &stmt, nil)
        bind(stmt, 1, profile)
        var out: [MovieItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(MovieItem(
                id: text(stmt, 0), name: text(stmt, 1), group: text(stmt, 2), url: text(stmt, 3),
                poster: text(stmt, 4), plot: text(stmt, 5),
                series: sqlite3_column_int(stmt, 6) == 1,
                watched: sqlite3_column_int(stmt, 7) == 1,
                position: sqlite3_column_double(stmt, 8)
            ))
        }
        sqlite3_finalize(stmt)
        return out
    }

    private func readProgrammes() -> [ProgrammeItem] {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT id, channel, title, start, stop, detail FROM programmes ORDER BY start;", -1, &stmt, nil)
        var out: [ProgrammeItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(ProgrammeItem(
                id: text(stmt, 0), channelId: text(stmt, 1), title: text(stmt, 2),
                start: sqlite3_column_double(stmt, 3), stop: sqlite3_column_double(stmt, 4), detail: text(stmt, 5)
            ))
        }
        sqlite3_finalize(stmt)
        return out
    }

    private func exec(_ sql: String) {
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func run(_ sql: String, _ values: [Any]) {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        for (i, value) in values.enumerated() {
            if let s = value as? String { bind(stmt, Int32(i + 1), s) }
            if let d = value as? Double { sqlite3_bind_double(stmt, Int32(i + 1), d) }
        }
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    private func bind(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }

    private func text(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: c)
    }
}
