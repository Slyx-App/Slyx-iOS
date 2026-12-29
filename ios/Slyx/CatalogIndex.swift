// Copyright (C) 2026 YAi. All rights reserved.
import Foundation

struct CatalogIndex {
    let identity = UUID()
    var channels = [ChannelItem]()
    var numbers = [String: Int]()
    var byID = [String: ChannelItem]()
    var groups = [String: [ChannelItem]]()
    var names = [String]()
    var protectionGroups = [String]()
    var films = [MovieItem]()
    var shows = [MovieItem]()
    var filmGroups = [String]()
    var seriesGroups = [String]()
    var videos = [MovieItem]()

    static func build(channels: [ChannelItem], movies: [MovieItem], sources: [SourceRecord], hidden: Set<String>) -> CatalogIndex {
        let active = Set(sources.filter(\.enabled).map(\.id))
        let allowLegacy = !sources.contains { $0.id == "demo" } || active.contains("demo")
        func enabled(_ id: String) -> Bool {
            guard let separator = id.firstIndex(of: "|") else { return allowLegacy }
            return active.contains(String(id[..<separator]))
        }
        var result = CatalogIndex()
        for item in channels where !item.hidden && !hidden.contains(item.group) && enabled(item.id) {
            result.channels.append(item)
            result.numbers[item.id] = result.channels.count
            result.byID[item.id] = item
            result.groups[item.group, default: []].append(item)
        }
        result.names = result.groups.keys.sorted()
        result.protectionGroups = Set(channels.map(\.group)).sorted()
        var films = Set<String>(), shows = Set<String>()
        for item in movies where !hidden.contains(item.group) && enabled(item.id) {
            result.videos.append(item)
            if item.series {
                shows.insert(item.group)
                result.shows.append(item)
            } else {
                films.insert(item.group)
                result.films.append(item)
            }
        }
        result.filmGroups = films.sorted()
        result.seriesGroups = shows.sorted()
        return result
    }
}
