// Copyright (C) 2026 YAi. All rights reserved.
import Foundation
import SlyxCore

struct ParsedPlaylist {
    var channels: [ChannelItem] = []
    var movies: [MovieItem] = []
    var episodes: [String: [EpisodeItem]] = [:]
    var groups: [String] = []
    var guides: [String] = []
    var moviesFailed = false
    var seriesFailed = false
    var expiresAt: Double?
}

enum SourceFailure: Error { case code(String) }

/// Переводит ответ ядра в модели приложения. Разбор и сеть — в SlyxCore, здесь только ключи с именем источника.
enum PlaylistParser {
    private static let chunk = 2_000

    static func convert(_ catalog: CoreCatalog, prefix: String) throws -> ParsedPlaylist {
        if !catalog.error.isEmpty { throw SourceFailure.code(catalog.error) }
        var result = ParsedPlaylist(groups: catalog.groups, guides: catalog.guideUrls,
                                    moviesFailed: catalog.moviesFailed, seriesFailed: catalog.seriesFailed,
                                    expiresAt: catalog.expiresAt > 0 ? Double(catalog.expiresAt) : nil)
        var seen = Set<String>()
        let channels = catalog.channels
        result.channels.reserveCapacity(channels.count)
        for start in stride(from: 0, to: channels.count, by: chunk) {
            autoreleasepool {
                for ch in channels[start..<min(start + chunk, channels.count)] {
                    let id = prefix + ch.id
                    guard seen.insert(id).inserted else { continue }
                    result.channels.append(ChannelItem(
                        id: id, name: ch.name, group: named(ch.group, "slyx-default-live"), url: ch.url ?? ch.cmd ?? "",
                        logo: ch.logo ?? "", tvgId: ch.tvgId ?? "", catchup: ch.catchup != nil,
                        favorite: false, hidden: false, locked: ch.adult, archiveKind: ch.catchup?.type.name,
                        archiveTemplate: ch.catchup?.source, archiveDays: ch.catchup.map { Int($0.days) },
                        headers: headers(ch.headers.asMap()), epgShift: Int(ch.epgShiftMinutes), number: ch.number.map { Int(truncating: $0) }))
                }
            }
        }
        let movies = catalog.movies
        for start in stride(from: 0, to: movies.count, by: chunk) {
            autoreleasepool {
                for item in movies[start..<min(start + chunk, movies.count)] {
                    let id = prefix + item.id
                    guard seen.insert(id).inserted else { continue }
                    result.movies.append(MovieItem(
                        id: id, name: item.name, group: named(item.group, "slyx-default-movies"), url: item.url ?? item.cmd ?? "",
                        poster: item.poster ?? "", plot: about(item.year?.stringValue, item.rating, item.genre, item.plot),
                        series: false, watched: false, position: 0, headers: headers(item.headers.asMap())))
                }
            }
        }
        for show in catalog.series {
            let id = prefix + "show:" + show.id
            guard seen.insert(id).inserted else { continue }
            result.movies.append(MovieItem(
                id: id, name: show.name, group: named(show.group, "slyx-default-series"), url: "", poster: show.poster ?? "",
                plot: about(show.year?.stringValue, show.rating, show.genre, show.plot), series: true, watched: false, position: 0))
            var list = [EpisodeItem](), known = Set<String>()
            for season in show.seasons {
                for episode in season.episodes where known.insert(episode.id).inserted {
                    list.append(EpisodeItem(id: prefix + episode.id, seriesId: id, season: Int(season.number), number: Int(episode.number),
                                            title: episode.title ?? "", url: episode.url ?? episode.cmd ?? "", headers: headers(episode.headers.asMap())))
                }
            }
            if !list.isEmpty { result.episodes[id] = list }
        }
        return result
    }

    private static func named(_ group: String?, _ fallback: String) -> String {
        guard let group, !group.isEmpty else { return fallback }
        return group
    }

    private static func headers(_ map: [String: String]) -> [String: String]? { map.isEmpty ? nil : map }

    private static func about(_ year: String?, _ rating: String?, _ genre: String?, _ plot: String?) -> String {
        let top = [year, genre, rating.flatMap { ["", "0", "0.0"].contains($0) ? nil : "★ " + $0 }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return [top, plot ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// Принимает программу частями и сразу кладёт её в базу.
final class GuideWriter: NSObject, GuideSink, @unchecked Sendable {
    private let catalog: CatalogStore
    private let source: String
    private let prefix: String
    private var started: Bool
    private let now = Int64(Date().timeIntervalSince1970)
    /// Каналы, у которых есть программа сейчас или дальше: запасные адреса их не трогают.
    private(set) var filled = Set<String>()
    private(set) var count = 0

    init(catalog: CatalogStore, source: String, prefix: String = "", started: Bool = false) {
        self.catalog = catalog
        self.source = source
        self.prefix = prefix
        self.started = started
    }

    func rows(rows: [GuideRow]) {
        autoreleasepool {
            // Прежняя программа убирается только тогда, когда новая уже пришла.
            if !started { started = true; catalog.clearUpcoming(source: source) }
            count += rows.count
            catalog.add(source: source, programmes: rows.map { row in
                let channel = prefix + row.channel
                if row.stop > now { filled.insert(channel) }
                return ProgrammeItem(id: row.event, channelId: channel, title: row.title, start: Double(row.start), stop: Double(row.stop), detail: row.detail)
            })
        }
    }
}
