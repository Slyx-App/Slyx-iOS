// Copyright (C) 2026 YAi. All rights reserved.
import Foundation
import Network
import SwiftUI
import Darwin
import SlyxCore

@MainActor
final class AppStore: ObservableObject {
    @Published var profiles: [Profile] = []
    @Published var currentProfile: Profile?
    @Published var sources: [SourceRecord] = []
    @Published var channels: [ChannelItem] = []
    @Published var movies: [MovieItem] = []
    @Published var programmes: [ProgrammeItem] = [] { didSet { guideIndex = Dictionary(grouping: programmes, by: \.channelId) } }
    @Published var recent: [String] = []
    @Published var language = "ru"
    @Published var theme = "neon"
    @Published var appearance = "dark"
    @Published var shell = "classic"
    @Published var mode = "full"
    @Published var wifiOnly = false
    @Published var keepDays = 3
    @Published var parentalPin = ""
    @Published var parentalHash = ""
    @Published var hiddenGroups: [String] = []
    @Published var refreshHours = 6
    @Published var errorText: String?
    @Published var loading = false
    @Published var log: [String] = []
    @Published var showSettings = false
    @Published var playing: ChannelItem?
    @Published var playingMovie: MovieItem?
    @Published var catchupURL: String?
    @Published var catchupTitle: String?
    @Published var pendingLocked: ChannelItem?
    @Published var lockedGroups: [String] = []
    @Published var episodes: [String: [EpisodeItem]] = [:]
    @Published var catalogReady = false

    private var channelMap: [String: [ChannelItem]] = [:]
    private var movieMap: [String: [MovieItem]] = [:]
    private var recentMap: [String: [String]] = [:]
    nonisolated private let catalog = CatalogStore()

    init() {
        loadSettings()
        startRefreshLoop()
        if profiles.isEmpty {
            profiles = [
                Profile(id: "guest", name: L10n.t("guest", language), pin: nil, guest: true),
                Profile(id: "home", name: "Дом", pin: nil, guest: false),
            ]
            save()
        }
        Task { await restoreCatalog() }
    }

    func t(_ key: String) -> String { L10n.t(key, language) }

    func persistSettings() { save() }

    nonisolated func runBenchmark() async {
        let marker = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("slyx-benchmark.txt")
        try? "benchmark=started\n".write(to: marker, atomically: true, encoding: .utf8)
        let started = Date()
        var text = "#EXTM3U\n"
        text.reserveCapacity(4_000_000)
        for i in 0..<50_000 {
            text += "#EXTINF:-1 group-title=\"Группа \(i % 40)\",Канал \(i)\nhttps://example.invalid/live/\(i).m3u8\n"
        }
        for i in 0..<100_000 {
            text += "#EXTINF:-1 group-title=\"Фильмы\",Фильм \(i)\nhttps://example.invalid/movie/\(i).mp4\n"
        }
        let parsedAt = Date()
        let parsed = PlaylistParser.parse(text)
        let parseMs = Int(Date().timeIntervalSince(parsedAt) * 1000)
        let writeAt = Date()
        catalog.replace(profile: "bench", channels: parsed.channels, movies: parsed.movies)
        let writeMs = Int(Date().timeIntervalSince(writeAt) * 1000)
        let readAt = Date()
        let channelsBack = catalog.channels(profile: "bench")
        let moviesBack = catalog.movies(profile: "bench")
        let readMs = Int(Date().timeIntervalSince(readAt) * 1000)
        let totalMs = Int(Date().timeIntervalSince(started) * 1000)
        let report = """
        channels=\(channelsBack.count)
        movies=\(moviesBack.count)
        parseMs=\(parseMs)
        writeMs=\(writeMs)
        readMs=\(readMs)
        totalMs=\(totalMs)
        memoryMB=\(memoryMB())
        """
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("slyx-benchmark.txt")
        try? report.write(to: url, atomically: true, encoding: .utf8)
    }

    nonisolated private func memoryMB() -> Int {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Int(info.resident_size / 1_048_576)
    }

    private func startRefreshLoop() {
        Task { [weak self] in
            while let self {
                let hours = max(self.refreshHours, 1)
                try? await Task.sleep(nanoseconds: UInt64(hours) * 3600 * 1_000_000_000)
                await self.refreshEnabled()
            }
        }
    }

    var palette: Palette {
        let dark = appearance == "system" ? UITraitCollection.current.userInterfaceStyle != .light : appearance != "light"
        return Theme.palette(name: shell == "vizo" ? "violet" : theme, dark: dark)
    }

    func select(_ profile: Profile) {
        currentProfile = profile
        channels = channelMap[profile.id] ?? []
        movies = movieMap[profile.id] ?? []
        recent = recentMap[profile.id] ?? []
        if sources.contains(where: { $0.profileId == profile.id && $0.enabled && $0.refreshOnLaunch }) {
            Task { await refreshEnabled() }
        }
    }

    func addProfile(name: String, pin: String?) {
        let stored = (pin?.isEmpty == false) ? PinHash.make(pin!) : nil
        let p = Profile(id: UUID().uuidString, name: name, pin: stored, guest: false)
        profiles.append(p)
        save()
    }

    func pinMatches(_ profile: Profile, _ pin: String) -> Bool {
        PinHash.matches(pin, stored: profile.pin)
    }

    func setParentalPin(_ pin: String) {
        parentalPin = ""
        parentalHash = pin.isEmpty ? "" : PinHash.make(pin)
        save()
    }

    func parentalMatches(_ pin: String) -> Bool {
        if parentalHash.isEmpty { return parentalPin.isEmpty || parentalPin == pin }
        return PinHash.matches(pin, stored: parentalHash)
    }

    func loadDemo() async {
        guard let pid = currentProfile?.id else { return }
        let source = SourceRecord(id: "demo", profileId: pid, name: "Демо", kind: "m3u", url: "demo", login: "", password: "", mac: "", serial: "", model: "MAG250", enabled: true, refreshOnLaunch: false, epgUrls: [])
        let parsed = PlaylistParser.parse(Self.demoPlaylist)
        episodes.merge(parsed.episodes) { _, new in new }
        if let idx = sources.firstIndex(where: { $0.id == "demo" && $0.profileId == pid }) { sources[idx] = source }
        else { sources.append(source) }
        channelMap[pid] = parsed.channels
        movieMap[pid] = parsed.movies
        channels = parsed.channels
        movies = parsed.movies
        catalog.replace(profile: pid, channels: parsed.channels, movies: parsed.movies)
        let now = Date().timeIntervalSince1970
        programmes = parsed.channels.enumerated().map { index, channel in
            ProgrammeItem(id: "demo-\(channel.id)", channelId: channel.id, title: index == 0 ? "Утренний эфир" : "Вечерний эфир", start: now - 1800, stop: now + 1800, detail: "Выдуманная передача для проверки программы.")
        }
        catalog.replaceProgrammes(programmes, keepDays: keepDays)
        save()
    }

    nonisolated static let demoPlaylist = """
    #EXTM3U
    #EXTINF:-1 group-title="Эфир",Демо эфир
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 group-title="Эфир" catchup="shift",Демо архив
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 group-title="Фильмы",Демо фильм
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    """

    func sourcesForCurrent() -> [SourceRecord] {
        guard let id = currentProfile?.id else { return [] }
        return sources.filter { $0.profileId == id }
    }

    func checkAndSave(_ source: SourceRecord, checkOnly: Bool = false) async -> String? {
        loading = true
        defer { loading = false }
        do {
            var saved = source
            if saved.kind == "stalker" && saved.mac.isEmpty { saved.mac = PinHash.randomMac() }
            let loaded = try await loadSource(saved)
            if loaded.channels.isEmpty && loaded.movies.isEmpty {
                return "Источник ответил, но каналов и фильмов нет."
            }
            if checkOnly { return nil }
            if let idx = sources.firstIndex(where: { $0.id == saved.id }) {
                sources[idx] = saved
            } else {
                sources.append(saved)
            }
            let profileId = saved.profileId
            let prefix = saved.id + "|"
            let oldChannels = channelMap[profileId] ?? []
            let oldMovies = movieMap[profileId] ?? []
            let oldGuide = programmes
            let merged = await Task.detached {
                let prior = Dictionary(oldChannels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let kept = oldChannels.filter { !$0.id.hasPrefix(prefix) && $0.id.contains("|") } + loaded.channels.map { ch in
                    var copy = ch
                    if let old = prior[ch.id] { copy.favorite = old.favorite; copy.hidden = old.hidden; copy.locked = old.locked }
                    return copy
                }
                let movies = oldMovies.filter { !$0.id.hasPrefix(prefix) && $0.id.contains("|") } + loaded.movies
                let guide = oldGuide.filter { !$0.channelId.hasPrefix(prefix) } + loaded.guide
                return (kept, movies, guide)
            }.value
            let (kept, moviesToStore, programmesToStore) = merged
            channelMap[saved.profileId] = kept
            movieMap[saved.profileId] = moviesToStore
            if currentProfile?.id == saved.profileId {
                channels = kept
                movies = moviesToStore
            }
            programmes = programmesToStore
            episodes.merge(loaded.episodes) { _, new in new }
            cacheEpisodes()
            let days = keepDays
            await Task.detached { [catalog] in
                catalog.replace(profile: profileId, channels: kept, movies: moviesToStore)
                catalog.replaceProgrammes(programmesToStore, keepDays: days)
            }.value
            save()
            return nil
        } catch {
            let message = human(error)
            note(message)
            return message
        }
    }

    func refreshEnabled() async {
        if wifiOnly, !(await Task.detached { self.onWiFi() }.value) {
            note("Обновление отложено: включено «только по Wi-Fi».")
            return
        }
        for source in sourcesForCurrent() where source.enabled {
            _ = await checkAndSave(source)
        }
    }

    nonisolated private func onWiFi() -> Bool {
        let monitor = NWPathMonitor()
        let queue = DispatchQueue(label: "app.slyx.path")
        let lock = DispatchSemaphore(value: 0)
        var wifi = false
        monitor.pathUpdateHandler = { path in
            wifi = path.status == .satisfied && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
            lock.signal()
        }
        monitor.start(queue: queue)
        _ = lock.wait(timeout: .now() + 1)
        monitor.cancel()
        return wifi
    }

    func deleteSource(_ source: SourceRecord) {
        sources.removeAll { $0.id == source.id }
        save()
    }

    func setEnabled(_ source: SourceRecord, _ enabled: Bool) {
        guard let idx = sources.firstIndex(where: { $0.id == source.id }) else { return }
        sources[idx].enabled = enabled
        save()
    }

    func toggleFavorite(_ channel: ChannelItem) {
        guard let i = channels.firstIndex(where: { $0.id == channel.id }) else { return }
        channels[i].favorite.toggle()
        if let pid = currentProfile?.id {
            channelMap[pid] = channels
            Task.detached { [catalog, channels, movies] in catalog.replace(profile: pid, channels: channels, movies: movies) }
        }
        save()
    }

    func markWatched(_ movie: MovieItem) {
        guard let i = movies.firstIndex(where: { $0.id == movie.id }) else { return }
        movies[i].watched = true
        if let pid = currentProfile?.id {
            movieMap[pid] = movies
            Task.detached { [catalog, channels, movies] in catalog.replace(profile: pid, channels: channels, movies: movies) }
        }
        save()
    }

    func remember(_ channel: ChannelItem) {
        recent.removeAll { $0 == channel.id }
        recent.insert(channel.id, at: 0)
        if recent.count > 30 { recent = Array(recent.prefix(30)) }
        if let pid = currentProfile?.id { recentMap[pid] = recent }
        save()
    }

    func visibleChannels() -> [ChannelItem] {
        let active = Set(sourcesForCurrent().filter(\.enabled).map(\.id))
        return channels.filter { !$0.hidden && !hiddenGroups.contains($0.group) && (!$0.id.contains("|") || active.contains(String($0.id.prefix { $0 != "|" }))) }
    }

    func exportSources() -> Data? {
        let mine = sourcesForCurrent().map { s -> [String: String] in
            ["name": s.name, "kind": s.kind, "url": s.url, "login": s.login, "password": s.password, "mac": s.mac]
        }
        return try? JSONSerialization.data(withJSONObject: mine, options: [.prettyPrinted])
    }

    func importSources(_ data: Data) {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: String]], let pid = currentProfile?.id else { return }
        for item in arr {
            let s = SourceRecord(id: UUID().uuidString, profileId: pid, name: item["name"] ?? "Источник", kind: item["kind"] ?? "m3u", url: item["url"] ?? "", login: item["login"] ?? "", password: item["password"] ?? "", mac: item["mac"] ?? "", serial: "", model: "MAG250", enabled: true, refreshOnLaunch: true, epgUrls: [])
            sources.append(s)
        }
        save()
    }

    func positionKey(_ id: String) -> String { "position." + (currentProfile?.id ?? "") + "." + id }
    func episodeKey(_ id: String) -> String { "episode." + (currentProfile?.id ?? "") + "." + id }

    func currentProgramme(_ id: String) -> ProgrammeItem? {
        let now = Date().timeIntervalSince1970
        return guideIndex[id]?.first { $0.start <= now && now < $0.stop }
    }

    private(set) var guideIndex: [String: [ProgrammeItem]] = [:]

    func episodes(for seriesId: String) -> [EpisodeItem] {
        (episodes[seriesId] ?? []).sorted { ($0.season, $0.number) < ($1.season, $1.number) }
    }

    private func core(_ source: SourceRecord, action: String, key: String = "", command: String = "", programme: ProgrammeItem? = nil) async throws -> String {
        let config = String(decoding: try JSONEncoder().encode(source), as: UTF8.self)
        let result = try await SlyxBridge.shared.provider(config: config, action: action, key: key,
            command: command, start: Int64(programme?.start ?? 0),
            duration: Int64(programme.map { $0.stop - $0.start } ?? 0),
            event: programme?.id.components(separatedBy: "|").last ?? "")
        guard !result.isEmpty else { throw URLError(.cannotParseResponse) }
        return result
    }

    func loadSeries(_ series: MovieItem) async {
        guard series.series, episodes[series.id] == nil,
              let source = sourcesForCurrent().first(where: { series.id.hasPrefix($0.id + "|") && $0.enabled }) else { return }
        let key = String(series.id.dropFirst(source.id.count + 1))
        guard let json = try? await core(source, action: "series", key: key),
              let list = PlaylistParser.decode(json)?.episodes[key] else { return }
        episodes[series.id] = list.map { item in
            var copy = item
            copy.id = source.id + "|" + item.id
            copy.seriesId = series.id
            return copy
        }
        cacheEpisodes()
    }

    private func cacheEpisodes() {
        let snapshot = episodes
        let file = fileURL().deletingLastPathComponent().appendingPathComponent("episodes.json")
        episodeQueue.async {
            try? JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtection])
        }
    }
    private let episodeQueue = DispatchQueue(label: "app.slyx.episodes")

    func openChannel(_ ch: ChannelItem, programme: ProgrammeItem? = nil, unlocked: Bool = false) {
        guard !ch.hidden, !hiddenGroups.contains(ch.group) else { return }
        if !unlocked && (ch.locked || lockedGroups.contains(ch.group)) {
            pendingProgramme = programme
            pendingLocked = ch
            return
        }
        let source = sourcesForCurrent().first { ch.id.hasPrefix($0.id + "|") }
        guard source?.enabled != false else { return }
        let profile = currentProfile?.id
        Task {
            var selected = ch
            var stream = ch.url
            if let source, source.kind == "stalker" || (source.kind == "xtream" && programme != nil) {
                do {
                    stream = try await core(source, action: "link", key: String(ch.id.dropFirst(source.id.count + 1)), command: ch.url, programme: programme)
                } catch { errorText = human(error); return }
            } else if let programme {
                stream = archiveURL(stream, start: programme.start, stop: programme.stop)
            }
            guard profile == currentProfile?.id else { return }
            selected.url = stream
            catchupURL = programme == nil ? nil : stream
            catchupTitle = programme?.title
            remember(ch)
            playing = selected
        }
    }
    var pendingProgramme: ProgrammeItem?

    private func loadSource(_ source: SourceRecord) async throws -> ParsedPlaylist {
        var json: String?
        if source.kind != "m3u" { json = try await core(source, action: "catalog") }
        return try await buildCatalog(source, json: json)
    }

    nonisolated private func buildCatalog(_ source: SourceRecord, json: String?) async throws -> ParsedPlaylist {
        var parsed: ParsedPlaylist
        if let json {
            guard let decoded = PlaylistParser.decode(json) else { throw URLError(.cannotParseResponse) }
            parsed = decoded
        } else if let url = URL(string: source.url), ["http", "https"].contains(url.scheme ?? ""), url.pathExtension.lowercased() != "gz" {
            let (bytes, response) = try await URLSession.shared.bytes(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            var stream = PlaylistStream()
            for try await line in bytes.lines { stream.add(line) }
            parsed = stream.finish()
        } else {
            parsed = PlaylistParser.parse(try await fetchText(source.url))
        }
        let prefix = source.id + "|"
        for i in parsed.channels.indices { parsed.channels[i].id = prefix + parsed.channels[i].id }
        for i in parsed.movies.indices { parsed.movies[i].id = prefix + parsed.movies[i].id }
        var groups: [String: [EpisodeItem]] = [:]
        for (id, items) in parsed.episodes {
            groups[prefix + id] = items.map { item in
                var copy = item
                copy.id = prefix + item.id
                copy.seriesId = prefix + id
                return copy
            }
        }
        parsed.episodes = groups
        for i in parsed.guide.indices {
            let event = parsed.guide[i]
            parsed.guide[i].channelId = prefix + event.channelId
            parsed.guide[i].id = prefix + event.channelId + "|" + String(event.start) + "|" + event.id
        }
        for epg in Set(parsed.epg + source.epgUrls) where !epg.isEmpty {
            if let xml = try? await fetchText(epg) { parsed.guide += parseXmltv(xml, channels: parsed.channels) }
        }
        return parsed
    }

    nonisolated private func fetchText(_ urlString: String) async throws -> String {
        if urlString == "demo" { return Self.demoPlaylist }
        if urlString.hasPrefix("file:") || urlString.hasPrefix("/") {
            guard let path = urlString.hasPrefix("file:") ? URL(string: urlString)?.path : Optional(urlString) else { throw URLError(.badURL) }
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let plain = data.starts(with: [0x1F, 0x8B]) ? try Gzip.decompress(data) : data
            return String(data: plain, encoding: .utf8) ?? String(data: plain, encoding: .isoLatin1) ?? ""
        }
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let plain = data.starts(with: [0x1F, 0x8B]) ? try Gzip.decompress(data) : data
        return String(data: plain, encoding: .utf8) ?? String(data: plain, encoding: .isoLatin1) ?? ""
    }

    nonisolated private func parseXmltv(_ xml: String, channels: [ChannelItem]) -> [ProgrammeItem] {
        var out: [ProgrammeItem] = []
        var lookup = [String: String]()
        for ch in channels { lookup[ch.name] = ch.id; if !ch.tvgId.isEmpty { lookup[ch.tvgId] = ch.id } }
        let parts = xml.components(separatedBy: "<programme")
        for part in parts.dropFirst() {
            let channel = attrXml(part, "channel")
            let title = textBetween(part, "title")
            let start = xmltvTime(attrXml(part, "start"))
            let stop = xmltvTime(attrXml(part, "stop"))
            guard let mapped = lookup[channel], start > 0 else { continue }
            if !title.isEmpty {
                out.append(ProgrammeItem(id: "\(mapped)-\(start)", channelId: mapped, title: title, start: start, stop: stop == 0 ? start + 3600 : stop, detail: textBetween(part, "desc")))
            }
        }
        return out
    }

    private func human(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet: return "Нет сети. Проверьте подключение."
            case NSURLErrorTimedOut: return "Сервер не ответил вовремя."
            case NSURLErrorUserAuthenticationRequired: return "Неверный логин, пароль или MAC."
            case NSURLErrorBadURL: return "Адрес записан неверно."
            case NSURLErrorCannotDecodeContentData: return "Не удалось распаковать сжатый файл."
            default: return "Не удалось открыть источник. Проверьте адрес и доступ."
            }
        }
        return "Не удалось открыть источник."
    }

    private func note(_ message: String) {
        log.insert(LogRedactor.clean(message), at: 0)
        if log.count > 100 { log.removeLast() }
    }

    private func save() {
        let snap = AppSnapshot(profiles: profiles, sources: sources, channels: nil, movies: nil, programmes: nil, recent: recentMap, language: language, theme: theme, appearance: appearance, shell: shell, mode: mode, wifiOnly: wifiOnly, keepDays: keepDays, parentalPin: "", hiddenGroups: hiddenGroups, refreshHours: refreshHours, parentalHash: parentalHash, lockedGroups: lockedGroups)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: fileURL(), options: [.atomic, .completeFileProtection])
        }
    }

    private func loadSettings() {
        guard let data = try? Data(contentsOf: fileURL()), let snap = try? JSONDecoder().decode(AppSnapshot.self, from: data) else { return }
        profiles = snap.profiles
        sources = snap.sources
        recentMap = snap.recent
        language = snap.language
        theme = snap.theme
        appearance = snap.appearance
        shell = snap.shell
        mode = snap.mode
        wifiOnly = snap.wifiOnly
        keepDays = snap.keepDays
        parentalPin = snap.parentalPin
        parentalHash = snap.parentalHash ?? ""
        refreshHours = snap.refreshHours ?? 6
        hiddenGroups = snap.hiddenGroups
        lockedGroups = snap.lockedGroups ?? []
        if !parentalPin.isEmpty && parentalHash.isEmpty {
            parentalHash = PinHash.make(parentalPin)
            parentalPin = ""
        }
    }

    private func restoreCatalog() async {
        let catalog = self.catalog
        let file = fileURL()
        let loaded = await Task.detached {
        let legacy = try? Data(contentsOf: file)
        let snap = legacy.flatMap { try? JSONDecoder().decode(AppSnapshot.self, from: $0) }
            let stored = catalog.profilesWithCatalog()
            if stored.isEmpty, let snap, let channels = snap.channels, let movies = snap.movies {
                for id in Set(channels.keys).union(movies.keys) {
                    catalog.replace(profile: id, channels: channels[id] ?? [], movies: movies[id] ?? [])
                }
                if let programmes = snap.programmes {
                    catalog.replaceProgrammes(programmes, keepDays: snap.keepDays)
                }
            }
            var channels: [String: [ChannelItem]] = [:]
            var movies: [String: [MovieItem]] = [:]
            for id in catalog.profilesWithCatalog() where id != "bench" {
                channels[id] = catalog.channels(profile: id)
                movies[id] = catalog.movies(profile: id)
            }
            let data = try? Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("episodes.json"))
            let cached = data.flatMap { try? JSONDecoder().decode([String: [EpisodeItem]].self, from: $0) }
            return (channels, movies, catalog.programmes(), cached)
        }.value
        episodes.merge(loaded.3 ?? [:]) { current, _ in current }
        channelMap = loaded.0
        movieMap = loaded.1
        programmes = loaded.2
        catalogReady = true
        if let id = currentProfile?.id {
            channels = channelMap[id] ?? []
            movies = movieMap[id] ?? []
        }
    }

    private func fileURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("slyx-state.json")
    }
}

private func attrXml(_ text: String, _ key: String) -> String {
    guard let r = text.range(of: key + "=\"") else { return "" }
    let rest = text[r.upperBound...]
    guard let end = rest.firstIndex(of: "\"") else { return "" }
    return String(rest[..<end])
}

private func textBetween(_ text: String, _ tag: String) -> String {
    guard let start = text.range(of: "<\(tag)"), let gt = text[start.upperBound...].firstIndex(of: ">") else { return "" }
    let rest = text[text.index(after: gt)...]
    guard let end = rest.range(of: "</\(tag)>") else { return "" }
    return String(rest[..<end.lowerBound])
}

private func xmltvTime(_ text: String) -> Double {
    let digits = text.prefix(14)
    guard digits.count >= 12 else { return 0 }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = digits.count >= 14 ? "yyyyMMddHHmmss" : "yyyyMMddHHmm"
    if text.contains(" ") { f.dateFormat += " Z" }
    return f.date(from: text)?.timeIntervalSince1970 ?? 0
}
