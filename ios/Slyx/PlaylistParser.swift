// Copyright (C) 2026 YAi. All rights reserved.
import Foundation
#if canImport(SlyxCore)
import SlyxCore
#endif

struct ParsedPlaylist {
    var channels: [ChannelItem]
    var movies: [MovieItem]
    var epg: [String]
    var episodes: [String: [EpisodeItem]]
}

/// Сначала зовёт общее ядро SlyxCore. Если фреймворк не ответил, остаётся свой разбор того же формата.
enum PlaylistParser {
    static func parse(_ text: String) -> ParsedPlaylist {
        #if canImport(SlyxCore)
        if let parsed = parseWithCore(text) { return parsed }
        #endif
        return parseLocally(text)
    }

    #if canImport(SlyxCore)
    private static func parseWithCore(_ text: String) -> ParsedPlaylist? {
        let json = SlyxBridge.shared.parseM3u(text: text)
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var seen = Set<String>()
        let channels = (root["channels"] as? [[String: Any]] ?? []).compactMap { row -> ChannelItem? in
            guard let name = row["name"] as? String else { return nil }
            let url = row["url"] as? String ?? ""
            let id = unique(row["id"] as? String, name: name, url: url, seen: &seen)
            return ChannelItem(
                id: id,
                name: name,
                group: (row["group"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Эфир",
                url: url,
                logo: row["logo"] as? String ?? "",
                tvgId: row["tvgId"] as? String ?? "",
                catchup: row["catchup"] as? Bool ?? false,
                favorite: false, hidden: false, locked: false
            )
        }
        var movies = (root["movies"] as? [[String: Any]] ?? []).compactMap { row -> MovieItem? in
            guard let name = row["name"] as? String else { return nil }
            let group = row["group"] as? String ?? "Фильмы"
            let series = group.localizedCaseInsensitiveContains("сериал") || group.localizedCaseInsensitiveContains("series")
            return MovieItem(
                id: (row["id"] as? String) ?? stable(name + "|" + (row["url"] as? String ?? "")),
                name: name,
                group: group,
                url: row["url"] as? String ?? "",
                poster: row["poster"] as? String ?? "",
                plot: "",
                series: series,
                watched: false,
                position: 0
            )
        }
        var episodes: [String: [EpisodeItem]] = [:]
        for row in root["series"] as? [[String: Any]] ?? [] {
            guard let name = row["name"] as? String else { continue }
            let id = (row["id"] as? String) ?? stable(name)
            movies.append(MovieItem(
                id: id,
                name: name,
                group: (row["group"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Сериалы",
                url: "",
                poster: row["poster"] as? String ?? "",
                plot: "",
                series: true,
                watched: false,
                position: 0
            ))
            episodes[id] = (row["episodes"] as? [[String: Any]] ?? []).compactMap { ep in
                guard let title = ep["title"] as? String else { return nil }
                return EpisodeItem(
                    id: (ep["id"] as? String) ?? stable(title),
                    seriesId: id,
                    season: ep["season"] as? Int ?? 1,
                    number: ep["number"] as? Int ?? 1,
                    title: title,
                    url: ep["url"] as? String ?? ""
                )
            }
        }
        let epg = (root["epg"] as? [String]) ?? []
        if channels.isEmpty && movies.isEmpty { return nil }
        return ParsedPlaylist(channels: channels, movies: movies, epg: epg, episodes: episodes)
    }

    private static func unique(_ raw: String?, name: String, url: String, seen: inout Set<String>) -> String {
        var id = (raw?.isEmpty == false ? raw! : stable(name + "|" + url))
        if seen.contains(id) { id = stable(name + "|" + url + "|" + id) }
        seen.insert(id)
        return id
    }
    #endif

    private static func parseLocally(_ text: String) -> ParsedPlaylist {
        var channels: [ChannelItem] = []
        var movies: [MovieItem] = []
        var epg: [String] = []
        var pendingName = ""
        var pendingGroup = ""
        var pendingLogo = ""
        var pendingId = ""
        var catchup = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#EXTM3U") {
                if let range = line.range(of: "url-tvg=\"") {
                    let rest = line[range.upperBound...]
                    if let end = rest.firstIndex(of: "\"") {
                        epg.append(contentsOf: rest[..<end].split(separator: ",").map(String.init))
                    }
                }
                continue
            }
            if line.hasPrefix("#EXTINF:") {
                pendingName = line.split(separator: ",").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "Канал"
                pendingGroup = attr(line, "group-title")
                pendingLogo = attr(line, "tvg-logo")
                pendingId = attr(line, "tvg-id")
                catchup = line.contains("catchup=") || line.contains("tvg-rec=")
                continue
            }
            if line.isEmpty || line.hasPrefix("#") { continue }
            let series = pendingGroup.localizedCaseInsensitiveContains("сериал") || pendingGroup.localizedCaseInsensitiveContains("series") || line.contains("/series/")
            let movie = series || pendingGroup.localizedCaseInsensitiveContains("фильм") || pendingGroup.localizedCaseInsensitiveContains("movie") || line.contains("/movie/")
            if movie {
                movies.append(MovieItem(id: stable(pendingName + "|" + line), name: pendingName, group: pendingGroup.isEmpty ? (series ? "Сериалы" : "Фильмы") : pendingGroup, url: line, poster: pendingLogo, plot: "", series: series, watched: false, position: 0))
            } else {
                channels.append(ChannelItem(id: stable(pendingName + "|" + line), name: pendingName.isEmpty ? line : pendingName, group: pendingGroup.isEmpty ? "Эфир" : pendingGroup, url: line, logo: pendingLogo, tvgId: pendingId, catchup: catchup, favorite: false, hidden: false, locked: false))
            }
            pendingName = ""; pendingGroup = ""; pendingLogo = ""; pendingId = ""; catchup = false
        }
        return ParsedPlaylist(channels: channels, movies: movies, epg: epg, episodes: [:])
    }

    private static func attr(_ line: String, _ key: String) -> String {
        guard let r = line.range(of: key + "=\"") else { return "" }
        let rest = line[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return "" }
        return String(rest[..<end])
    }

    private static func stable(_ text: String) -> String {
        String(text.utf8.reduce(into: UInt64(5381)) { $0 = (($0 << 5) &+ $0) &+ UInt64($1) })
    }
}
