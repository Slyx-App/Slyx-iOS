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
    var guide: [ProgrammeItem] = []
}

enum PlaylistParser {
    static func parse(_ text: String) -> ParsedPlaylist {
        var stream = PlaylistStream()
        text.enumerateLines { line, _ in stream.add(line) }
        return stream.finish()
    }

    static func decode(_ json: String) -> ParsedPlaylist? {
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
                group: (row["group"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "slyx-default-live",
                url: url,
                logo: row["logo"] as? String ?? "",
                tvgId: row["tvgId"] as? String ?? "",
                catchup: row["catchup"] as? Bool ?? false,
                favorite: false, hidden: false, locked: row["adult"] as? Bool ?? false
            )
        }
        var movies = (root["movies"] as? [[String: Any]] ?? []).compactMap { row -> MovieItem? in
            guard let name = row["name"] as? String else { return nil }
            let group = (row["group"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "slyx-default-movies"
            let series = false
            return MovieItem(
                id: (row["id"] as? String) ?? stable(name + "|" + (row["url"] as? String ?? "")),
                name: name,
                group: group,
                url: row["url"] as? String ?? "",
                poster: row["poster"] as? String ?? "",
                plot: row["plot"] as? String ?? "",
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
                group: (row["group"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "slyx-default-series",
                url: "",
                poster: row["poster"] as? String ?? "",
                plot: row["plot"] as? String ?? "",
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
        return ParsedPlaylist(channels: channels, movies: movies, epg: epg, episodes: episodes, guide: (try? JSONDecoder().decode([ProgrammeItem].self, from: JSONSerialization.data(withJSONObject: root["guide"] ?? []))) ?? [])
    }

    private static func unique(_ raw: String?, name: String, url: String, seen: inout Set<String>) -> String {
        var id = (raw?.isEmpty == false ? raw! : stable(name + "|" + url))
        if seen.contains(id) { id = stable(name + "|" + url + "|" + id) }
        seen.insert(id)
        return id
    }
    private static func stable(_ text: String) -> String {
        String(text.utf8.reduce(into: UInt64(5381)) { $0 = (($0 << 5) &+ $0) &+ UInt64($1) })
    }
}

struct PlaylistStream {
    private var result = ParsedPlaylist(channels: [], movies: [], epg: [], episodes: [:])
    private var header = "#EXTM3U"
    private var chunk = ""
    private var count = 0
    private var seen = Set<String>()

    mutating func add(_ line: String) {
        if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        if line.hasPrefix("#EXTM3U") { header = line; return }
        chunk += line + "\n"
        if !line.hasPrefix("#") { count += 1 }
        if count >= 512 { flush() }
    }

    private mutating func flush() {
        guard !chunk.isEmpty else { return }
        defer { chunk = ""; count = 0 }
        autoreleasepool {
            let batch = SlyxBridge.shared.readBatch(text: header + "\n" + chunk)
            for ch in batch.channels where seen.insert(ch.id).inserted {
                result.channels.append(ChannelItem(id: ch.id, name: ch.name, group: ch.group ?? "slyx-default-live",
                    url: ch.url ?? "", logo: ch.logo ?? "", tvgId: ch.tvgId ?? "", catchup: ch.catchup != nil,
                    favorite: false, hidden: false, locked: ch.adult, archiveKind: ch.catchup?.type.name,
                    archiveTemplate: ch.catchup?.source, archiveDays: ch.catchup.map { Int($0.days) }))
            }
            for movie in batch.movies where seen.insert(movie.id).inserted {
                result.movies.append(MovieItem(id: movie.id, name: movie.name, group: movie.group ?? "slyx-default-movies",
                    url: movie.url ?? "", poster: movie.poster ?? "", plot: movie.plot ?? "",
                    series: false, watched: false, position: 0))
            }
            for show in batch.series {
                if seen.insert(show.id).inserted {
                    result.movies.append(MovieItem(id: show.id, name: show.name, group: show.group ?? "slyx-default-series",
                        url: "", poster: show.poster ?? "", plot: show.plot ?? "", series: true, watched: false, position: 0))
                }
                for season in show.seasons {
                    for episode in season.episodes where seen.insert(show.id + "|" + episode.id).inserted {
                        result.episodes[show.id, default: []].append(EpisodeItem(id: episode.id, seriesId: show.id,
                            season: Int(season.number), number: Int(episode.number), title: episode.title ?? show.name,
                            url: episode.url ?? ""))
                    }
                }
            }
            for address in batch.header.epgUrls where !result.epg.contains(address) { result.epg.append(address) }
        }
    }

    mutating func finish() -> ParsedPlaylist { flush(); return result }
}
