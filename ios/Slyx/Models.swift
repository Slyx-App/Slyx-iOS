// Copyright (C) 2026 YAi. All rights reserved.
import Foundation

struct Profile: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var pin: String?
    var guest: Bool
}

struct SourceRecord: Codable, Identifiable, Hashable {
    var id: String
    var profileId: String
    var name: String
    var kind: String
    var url: String
    var login: String
    var password: String
    var mac: String
    var serial: String
    var model: String
    var enabled: Bool
    var refreshOnLaunch: Bool
    var epgUrls: [String]
    var excludedGroups: [String]? = nil
    var skipAdult: Bool? = nil
    var deviceId: String? = nil
    var deviceId2: String? = nil
    var signature: String? = nil
    var timezone: String? = nil
    var portalLanguage: String? = nil
    var liveFormat: String? = nil
}

struct ChannelItem: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var group: String
    var url: String
    var logo: String
    var tvgId: String
    var catchup: Bool
    var favorite: Bool
    var hidden: Bool
    var locked: Bool
    var archiveKind: String? = nil
    var archiveTemplate: String? = nil
    var archiveDays: Int? = nil
}

struct MovieItem: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var group: String
    var url: String
    var poster: String
    var plot: String
    var series: Bool
    var watched: Bool
    var position: Double
}

struct EpisodeItem: Codable, Identifiable, Hashable {
    var id: String
    var seriesId: String
    var season: Int
    var number: Int
    var title: String
    var url: String
}

struct ProgrammeItem: Codable, Identifiable, Hashable {
    var id: String
    var channelId: String
    var title: String
    var start: Double
    var stop: Double
    var detail: String
}

struct AppSnapshot: Codable {
    var profiles: [Profile]
    var sources: [SourceRecord]
    var channels: [String: [ChannelItem]]?
    var movies: [String: [MovieItem]]?
    var programmes: [ProgrammeItem]?
    var recent: [String: [String]]
    var language: String
    var theme: String
    var appearance: String
    var shell: String
    var mode: String
    var wifiOnly: Bool
    var keepDays: Int
    var parentalPin: String
    var hiddenGroups: [String]
    var refreshHours: Int?
    var parentalHash: String?
    var lockedGroups: [String]?
}
