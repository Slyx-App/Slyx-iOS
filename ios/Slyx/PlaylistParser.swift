// Copyright (C) 2026 YAi. All rights reserved.
import Foundation

/// Разбор M3U на устройстве. Тот же формат, что понимает ядро; ядро подключается фреймворком SlyxCore.
enum PlaylistParser {
    static func parse(_ text: String) -> (channels: [ChannelItem], movies: [MovieItem], epg: [String]) {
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
        return (channels, movies, epg)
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
