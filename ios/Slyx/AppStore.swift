// Copyright (C) 2026 YAi. All rights reserved.
import Foundation
import Network
import SwiftUI
import Darwin

@MainActor
final class AppStore: ObservableObject {
    @Published var profiles: [Profile] = []
    @Published var currentProfile: Profile?
    @Published var sources: [SourceRecord] = []
    @Published var channels: [ChannelItem] = []
    @Published var movies: [MovieItem] = []
    @Published var programmes: [ProgrammeItem] = []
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
    private let catalog = CatalogStore()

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

    func runBenchmark() async {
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
        let parsed = await Task.detached { PlaylistParser.parse(text) }.value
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

    private func memoryMB() -> Int {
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
        let dark = appearance != "light"
        return Theme.palette(name: theme, dark: dark)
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

    static let demoPlaylist = """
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

    func checkAndSave(_ source: SourceRecord) async -> String? {
        loading = true
        defer { loading = false }
        do {
            let loaded = try await loadSource(source)
            if loaded.channels.isEmpty && loaded.movies.isEmpty {
                return "Источник ответил, но каналов и фильмов нет."
            }
            var saved = source
            if saved.kind == "stalker" && saved.mac.isEmpty {
                saved.mac = PinHash.randomMac()
            }
            if let idx = sources.firstIndex(where: { $0.id == saved.id }) {
                sources[idx] = saved
            } else {
                sources.append(saved)
            }
            let kept = mergeFlags(profile: saved.profileId, channels: loaded.channels)
            channelMap[saved.profileId] = kept
            movieMap[saved.profileId] = loaded.movies
            if currentProfile?.id == saved.profileId {
                channels = kept
                movies = loaded.movies
            }
            programmes = loaded.programmes
            episodes.merge(loaded.episodes) { _, new in new }
            let profileId = saved.profileId
            let moviesToStore = loaded.movies
            let programmesToStore = loaded.programmes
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
        if wifiOnly && !onWiFi() {
            note("Обновление отложено: включено «только по Wi-Fi».")
            return
        }
        for source in sourcesForCurrent() where source.enabled {
            _ = await checkAndSave(source)
        }
    }

    private func mergeFlags(profile: String, channels incoming: [ChannelItem]) -> [ChannelItem] {
        let previous = Dictionary((channelMap[profile] ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return incoming.map { item in
            guard let old = previous[item.id] else { return item }
            var copy = item
            copy.favorite = old.favorite
            copy.hidden = old.hidden
            copy.locked = old.locked
            return copy
        }
    }

    private func onWiFi() -> Bool {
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
            catalog.replace(profile: pid, channels: channels, movies: movies)
        }
        save()
    }

    func markWatched(_ movie: MovieItem) {
        guard let i = movies.firstIndex(where: { $0.id == movie.id }) else { return }
        movies[i].watched = true
        if let pid = currentProfile?.id {
            movieMap[pid] = movies
            catalog.replace(profile: pid, channels: channels, movies: movies)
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
        channels.filter { !$0.hidden && !hiddenGroups.contains($0.group) }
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

    func episodes(for seriesId: String) -> [EpisodeItem] {
        episodes[seriesId] ?? []
    }

    func loadSeries(_ series: MovieItem) async {
        guard series.series, episodes[series.id] == nil else { return }
        guard let source = sourcesForCurrent().first(where: { $0.kind == "xtream" && $0.enabled }) else { return }
        let base = source.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let auth = "username=\(enc(source.login))&password=\(enc(source.password))"
        let id = series.id.hasPrefix("xc-s:") ? String(series.id.dropFirst(5)) : series.id
        guard let text = try? await fetchText("\(base)/player_api.php?\(auth)&action=get_series_info&series_id=\(enc(id))") else { return }
        episodes[series.id] = parseXtreamEpisodes(text, seriesId: series.id, base: base, login: source.login, password: source.password)
    }

    private func loadSource(_ source: SourceRecord) async throws -> (channels: [ChannelItem], movies: [MovieItem], programmes: [ProgrammeItem], episodes: [String: [EpisodeItem]]) {
        switch source.kind {
        case "xtream":
            return try await loadXtream(source)
        case "stalker":
            return try await loadStalker(source)
        default:
            let text = try await fetchText(source.url)
            let parsed = PlaylistParser.parse(text)
            var programmes: [ProgrammeItem] = []
            let epgUrls = Array(Set(parsed.epg + source.epgUrls))
            for epg in epgUrls {
                if let xml = try? await fetchText(epg) {
                    programmes.append(contentsOf: parseXmltv(xml, channels: parsed.channels))
                }
            }
            return (parsed.channels, parsed.movies, programmes, parsed.episodes)
        }
    }

    private func loadXtream(_ source: SourceRecord) async throws -> (channels: [ChannelItem], movies: [MovieItem], programmes: [ProgrammeItem], episodes: [String: [EpisodeItem]]) {
        let base = source.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let auth = "username=\(enc(source.login))&password=\(enc(source.password))"
        let liveText = try await fetchText("\(base)/player_api.php?\(auth)&action=get_live_streams")
        let vodText = try await fetchText("\(base)/player_api.php?\(auth)&action=get_vod_streams")
        let seriesText = (try? await fetchText("\(base)/player_api.php?\(auth)&action=get_series")) ?? ""
        let live = jsonArray(liveText)
        let vod = jsonArray(vodText)
        let series = jsonArray(seriesText)
        if live.isEmpty && vod.isEmpty && series.isEmpty { throw URLError(.cannotParseResponse) }
        let channels = live.compactMap { row -> ChannelItem? in
            guard let id = string(row["stream_id"]), let name = string(row["name"]) else { return nil }
            let url = "\(base)/live/\(enc(source.login))/\(enc(source.password))/\(id).m3u8"
            return ChannelItem(id: "xc:\(id)", name: name, group: string(row["category_id"]) ?? "Эфир", url: url, logo: string(row["stream_icon"]) ?? "", tvgId: string(row["epg_channel_id"]) ?? "", catchup: string(row["tv_archive"]) == "1", favorite: false, hidden: false, locked: false)
        }
        let movies = vod.compactMap { row -> MovieItem? in
            guard let id = string(row["stream_id"]), let name = string(row["name"]) else { return nil }
            let ext = string(row["container_extension"]) ?? "mp4"
            let url = "\(base)/movie/\(enc(source.login))/\(enc(source.password))/\(id).\(ext)"
            return MovieItem(id: "xc:\(id)", name: name, group: string(row["category_id"]) ?? "Фильмы", url: url, poster: string(row["stream_icon"]) ?? "", plot: string(row["plot"]) ?? "", series: false, watched: false, position: 0)
        }
        let shows = series.compactMap { row -> MovieItem? in
            guard let id = string(row["series_id"]), let name = string(row["name"]) else { return nil }
            return MovieItem(id: "xc-s:\(id)", name: name, group: string(row["category_id"]) ?? "Сериалы", url: "", poster: string(row["cover"]) ?? "", plot: string(row["plot"]) ?? "", series: true, watched: false, position: 0)
        }
        var programmes: [ProgrammeItem] = []
        if let xml = try? await fetchText("\(base)/xmltv.php?\(auth)") {
            programmes = parseXmltv(xml, channels: channels)
        }
        return (channels, movies + shows, programmes, [:])
    }

    private func loadStalker(_ source: SourceRecord) async throws -> (channels: [ChannelItem], movies: [MovieItem], programmes: [ProgrammeItem], episodes: [String: [EpisodeItem]]) {
        let mac = source.mac.isEmpty ? PinHash.randomMac() : source.mac
        var request = URLRequest(url: URL(string: stalkerEndpoint(source.url))!)
        request.setValue("MAC=\(mac); stb_lang=ru; timezone=UTC", forHTTPHeaderField: "Cookie")
        request.setValue("Model: \(source.model); Link: WiFi", forHTTPHeaderField: "X-User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.contains("Authorization failed") { throw URLError(.userAuthenticationRequired) }
        // Каталог портала читается отдельным запросом после handshake; если портал не отдал список, сообщаем об этом.
        guard let token = token(from: text) else { throw URLError(.userAuthenticationRequired) }
        var list = URLRequest(url: URL(string: stalkerEndpoint(source.url) + "?type=itv&action=get_all_channels&JsHttpRequest=1-xml")!)
        list.setValue("MAC=\(mac)", forHTTPHeaderField: "Cookie")
        list.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (body, _) = try await URLSession.shared.data(for: list)
        let rows = jsonArray(String(data: body, encoding: .utf8) ?? "")
        let channels = rows.compactMap { row -> ChannelItem? in
            guard let name = string(row["name"]) else { return nil }
            let id = string(row["id"]) ?? name
            return ChannelItem(id: "stb:\(id)", name: name, group: string(row["tv_genre_id"]) ?? "Эфир", url: string(row["cmd"]) ?? "", logo: string(row["logo"]) ?? "", tvgId: id, catchup: true, favorite: false, hidden: false, locked: false)
        }
        let programmes = await fetchStalkerProgrammes(mac: mac, token: token, source: source)
        return (channels, [], programmes, [:])
    }

    private func fetchStalkerProgrammes(mac: String, token: String, source: SourceRecord) async -> [ProgrammeItem] {
        let endpoint = stalkerEndpoint(source.url).replacingOccurrences(of: "type=stb&action=handshake&JsHttpRequest=1-xml", with: "type=itv&action=get_epg_info&period=3&JsHttpRequest=1-xml")
        guard let url = URL(string: endpoint) else { return [] }
        var request = URLRequest(url: url)
        request.setValue("MAC=\(mac)", forHTTPHeaderField: "Cookie")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return [] }
        return parseStalkerEpg(String(data: data, encoding: .utf8) ?? "")
    }

    private func parseStalkerEpg(_ text: String) -> [ProgrammeItem] {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let js = (root["js"] as? [String: Any]) ?? root
        let payload = (js["data"] as? [String: Any]) ?? js
        var out: [ProgrammeItem] = []
        for (key, value) in payload {
            let rows = value as? [[String: Any]] ?? []
            for row in rows {
                let title = string(row["name"]) ?? string(row["title"]) ?? ""
                guard !title.isEmpty else { continue }
                let start = double(row["start_timestamp"]) ?? double(row["start"]) ?? 0
                let stop = double(row["stop_timestamp"]) ?? double(row["end_timestamp"]) ?? (start + 3600)
                let channel = string(row["ch_id"]) ?? key
                out.append(ProgrammeItem(id: "stb-epg-\(channel)-\(Int(start))", channelId: "stb:\(channel)", title: title, start: start, stop: stop, detail: string(row["descr"]) ?? ""))
            }
        }
        return out
    }

    private func parseXtreamEpisodes(_ text: String, seriesId: String, base: String, login: String, password: String) -> [EpisodeItem] {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = root["episodes"] else { return [] }
        var rows: [[String: Any]] = []
        if let dict = raw as? [String: [[String: Any]]] {
            rows = dict.values.flatMap { $0 }
        } else if let list = raw as? [[String: Any]] {
            rows = list
        } else if let nested = raw as? [[[String: Any]]] {
            rows = nested.flatMap { $0 }
        }
        return rows.enumerated().map { index, row in
            let id = string(row["id"]) ?? "\(index)"
            let ext = string(row["container_extension"]) ?? "mp4"
            let url = "\(base)/series/\(enc(login))/\(enc(password))/\(id).\(ext)"
            return EpisodeItem(
                id: "xc-e:\(id)",
                seriesId: seriesId,
                season: int(row["season"]) ?? 1,
                number: int(row["episode_num"]) ?? (index + 1),
                title: string(row["title"]) ?? "Серия \(index + 1)",
                url: url
            )
        }
    }

    private func fetchText(_ urlString: String) async throws -> String {
        if urlString == "demo" { return Self.demoPlaylist }
        if urlString.hasPrefix("file:") || urlString.hasPrefix("/") {
            let path = urlString.hasPrefix("file:") ? URL(string: urlString)!.path : urlString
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

    private func parseXmltv(_ xml: String, channels: [ChannelItem]) -> [ProgrammeItem] {
        var out: [ProgrammeItem] = []
        let parts = xml.components(separatedBy: "<programme")
        for part in parts.dropFirst() {
            let channel = attrXml(part, "channel")
            let title = textBetween(part, "title")
            let start = xmltvTime(attrXml(part, "start"))
            let stop = xmltvTime(attrXml(part, "stop"))
            let mapped = channels.first { $0.tvgId == channel || $0.name == channel }?.id ?? channel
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
            try? data.write(to: fileURL(), options: .atomic)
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
        let legacy = try? Data(contentsOf: fileURL())
        let snap = legacy.flatMap { try? JSONDecoder().decode(AppSnapshot.self, from: $0) }
        let loaded = await Task.detached {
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
            for id in catalog.profilesWithCatalog() {
                channels[id] = catalog.channels(profile: id)
                movies[id] = catalog.movies(profile: id)
            }
            return (channels, movies, catalog.programmes())
        }.value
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

private func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }

private func stalkerEndpoint(_ portal: String) -> String {
    var url = portal.trimmingCharacters(in: .whitespaces)
    if !url.contains("://") { url = "http://" + url }
    if url.hasSuffix("/c/") || url.hasSuffix("/c") { url = url.replacingOccurrences(of: "/c/", with: "/").replacingOccurrences(of: "/c", with: "/") }
    if !url.hasSuffix("/") { url += "/" }
    return url + "portal.php?type=stb&action=handshake&JsHttpRequest=1-xml"
}

private func token(from text: String) -> String? {
    guard let r = text.range(of: "\"token\":\"") else { return nil }
    let rest = text[r.upperBound...]
    guard let end = rest.firstIndex(of: "\"") else { return nil }
    return String(rest[..<end])
}

private func jsonArray(_ text: String) -> [[String: Any]] {
    guard let data = text.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
    if let arr = obj as? [[String: Any]] { return arr }
    if let dict = obj as? [String: Any], let js = dict["js"] as? [String: Any], let data = js["data"] as? [[String: Any]] { return data }
    return []
}

private func string(_ any: Any?) -> String? {
    if let s = any as? String { return s }
    if let n = any as? NSNumber { return n.stringValue }
    return nil
}

private func int(_ any: Any?) -> Int? {
    if let n = any as? Int { return n }
    if let n = any as? NSNumber { return n.intValue }
    if let s = any as? String { return Int(s) }
    return nil
}

private func double(_ any: Any?) -> Double? {
    if let n = any as? Double { return n }
    if let n = any as? NSNumber { return n.doubleValue }
    if let s = any as? String { return Double(s) }
    return nil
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
    return f.date(from: String(digits.prefix(f.dateFormat.count == 14 ? 14 : 12)))?.timeIntervalSince1970 ?? 0
}
