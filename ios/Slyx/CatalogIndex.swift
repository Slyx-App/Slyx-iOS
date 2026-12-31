// Copyright (C) 2026 YAi. All rights reserved.
import Foundation

struct CatalogIndex {
    let identity = UUID()
    var channels = [ChannelItem]()
    var numbers = [String: Int]()
    var byID = [String: ChannelItem]()
    var groups = [String: [ChannelItem]]()
    /// Категории в порядке провайдера.
    var names = [String]()
    /// Избранное по порядку категорий: так его видно в списке и так его листает плеер.
    var favorites = [ChannelItem]()
    var archived = [ChannelItem]()
    var protectionGroups = [String]()
    var films = [MovieItem]()
    var shows = [MovieItem]()
    var filmGroups = [String]()
    var seriesGroups = [String]()
    var videos = [MovieItem]()

    static func build(channels: [ChannelItem], movies: [MovieItem], hidden: Set<String>, order: [String]) -> CatalogIndex {
        var result = CatalogIndex()
        var seen = Set<String>(), found = [String]()
        for item in channels {
            if seen.insert(item.group).inserted { found.append(item.group) }
            guard !item.hidden && !hidden.contains(item.group) else { continue }
            result.channels.append(item)
            result.numbers[item.id] = result.channels.count
            result.byID[item.id] = item
            result.groups[item.group, default: []].append(item)
            if item.catchup { result.archived.append(item) }
        }
        let known = order.filter { seen.contains($0) }
        let listed = Set(known)
        result.protectionGroups = known + found.filter { !listed.contains($0) }
        result.names = result.protectionGroups.filter { result.groups[$0] != nil }
        result.favorites = result.names.flatMap { name in (result.groups[name] ?? []).filter(\.favorite) }

        var films = Set<String>(), shows = Set<String>()
        for item in movies where !hidden.contains(item.group) {
            result.videos.append(item)
            if item.series {
                if shows.insert(item.group).inserted { result.seriesGroups.append(item.group) }
                result.shows.append(item)
            } else {
                if films.insert(item.group).inserted { result.filmGroups.append(item.group) }
                result.films.append(item)
            }
        }
        return result
    }
}
