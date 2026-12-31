// Copyright (C) 2026 YAi. All rights reserved.
import Foundation
import Network
import SwiftUI
import Darwin
import AVFoundation
import SlyxCore

@MainActor
final class AppStore: ObservableObject {
    @Published var hiddenProfileIDs: [String] = UserDefaults.standard.stringArray(forKey: "hiddenProfiles") ?? [] {
        didSet { UserDefaults.standard.set(hiddenProfileIDs, forKey: "hiddenProfiles") }
    }
    @Published var profiles: [Profile] = []
    @Published var currentProfile: Profile? {
        didSet {
            if oldValue?.id != currentProfile?.id { index = CatalogIndex(); updateIndex() }
        }
    }
    @Published var sources: [SourceRecord] = [] { didSet { updateIndex() } }
    @Published var channels: [ChannelItem] = [] { didSet { updateIndex() } }
    @Published var movies: [MovieItem] = [] { didSet { updateIndex() } }
    @Published var programmes: [ProgrammeItem] = [] { didSet { guideRevision = UUID() } }
    private(set) var guideRevision = UUID()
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
    @Published var hiddenGroups: [String] = [] { didSet { updateIndex() } }
    @Published var refreshHours = 6
    @Published var errorText: String?
    @Published var loading = false
    @Published var log: [String] = []
    @Published var showSettings = false
    @Published var requestedTab: String?
    var pendingLocalPlayback: MovieItem?
    @Published var playing: ChannelItem?
    @Published var queue: [MovieItem] = []
    @Published private(set) var activeSeries: MovieItem?
    private var advancing = false
    func followingEpisode(_ id: String) -> EpisodeItem? {
        guard let series = activeSeries, let available = episodes[series.id] else { return nil }
        guard let current = available.first(where: { $0.id == id }) else { return nil }
        return available.filter { ($0.season, $0.number) > (current.season, current.number) }
            .min { ($0.season, $0.number) < ($1.season, $1.number) }
    }

    func nextInQueue(after id: String) {
        guard playingMovie?.id == id, !advancing else { return }
        if let series = activeSeries, let next = followingEpisode(id) {
            advancing = true
            let movie = MovieItem(id: next.id, name: "S" + String(next.season) + "E" + String(next.number) + " " + next.title,
                                  group: series.group, url: next.url, poster: series.poster, plot: series.plot,
                                  series: false, watched: false, position: 0)
            Task {
                defer { advancing = false }
                await launchVideo(movie, episode: true, parent: series, after: id)
            }
        } else if let index = queue.firstIndex(where: { $0.id == id }), index+1 < queue.count {
            playingMovie = queue[index+1]
        }
    }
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
                Profile(id: "home", name: L10n.t("home", language), pin: nil, guest: false),
            ]
            save()
        }
        Task { await restoreCatalog() }
        if let id = UserDefaults.standard.string(forKey: "autoProfile"), !hiddenProfileIDs.contains(id), let profile = profiles.first(where: { $0.id == id && ($0.pin ?? "").isEmpty }) { select(profile) }
    }

    func t(_ key: String) -> String { L10n.t(key, language) }

    func profileLabel(_ profile: Profile) -> String {
        if profile.guest { return t("guest") }
        if profile.id == "home" && ["ru","en","de","uk"].contains(where: { L10n.t("home",$0) == profile.name }) { return t("home") }
        return profile.name
    }

    func groupName(_ raw: String) -> String {
        if raw.hasPrefix("slyx-default-") { return t(String(raw.dropFirst("slyx-default-".count))) }
        return raw
    }

    func persistSettings() { save() }

    nonisolated func runBenchmark() async {
        let marker = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("slyx-benchmark.txt")
        try? "benchmark=started\n".write(to: marker, atomically: true, encoding: .utf8)
        let started = Date()
        var stream = PlaylistStream()
        let parsedAt = Date()
        for i in 0..<50_000 {
            stream.add("#EXTINF:-1 group-title=\"Группа \(i % 40)\",Канал \(i)")
            stream.add("https://example.invalid/live/\(i).m3u8")
        }
        for i in 0..<100_000 {
            stream.add("#EXTINF:-1 group-title=\"Фильмы\",Фильм \(i)")
            stream.add("https://example.invalid/movie/\(i).mp4")
        }
        let parsed = stream.finish()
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

    @Published var weekSlots: [Int] = UserDefaults.standard.array(forKey: "guideSlots") as? [Int] ?? [1980,2340,2580,3420] {
        didSet { UserDefaults.standard.set(weekSlots, forKey: "guideSlots") }
    }
    @Published var refreshStatus = ""
    @Published var refreshProgress: Double?
    @Published private(set) var guideOffers = [String]()

    func skipOffer(_ source: SourceRecord) {
        guideOffers.removeAll { $0 == source.id }
    }

    @Published var refreshMode = UserDefaults.standard.string(forKey: "guideRefreshMode") ?? "interval" {
        didSet { UserDefaults.standard.set(refreshMode, forKey: "guideRefreshMode") }
    }
    @Published var refreshMinute = UserDefaults.standard.integer(forKey: "guideRefreshMinute") {
        didSet { UserDefaults.standard.set(refreshMinute, forKey: "guideRefreshMinute") }
    }

    private func startRefreshLoop() {
        Task { [weak self] in
            while self != nil {
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                guard let self, !Task.isCancelled else { return }
                await self.refreshIfDue()
            }
        }
    }

    func refreshIfDue() async {
        guard catalogReady, !loading, let pid = currentProfile?.id, refreshMode != "manual" else { return }
        let last = UserDefaults.standard.object(forKey: "lastRefresh." + pid) as? Date ?? .distantPast
        let now = Date()
        if refreshMode == "weekly" {
            let cal = Calendar.current
            let due = weekSlots.contains { slot in
                let parts = DateComponents(hour: (slot % 1440) / 60, minute: slot % 60, weekday: slot / 1440 + 1)
                guard let previous = cal.nextDate(after: now, matching: parts, matchingPolicy: .nextTime, direction: .backward) else { return false }
                return previous > last
            }
            guard due else { return }
        } else if refreshMode == "daily" {
            let time = Calendar.current.startOfDay(for: now).addingTimeInterval(Double(refreshMinute) * 60)
            guard now >= time && last < time else { return }
        } else if now.timeIntervalSince(last) < Double(max(refreshHours, 1)) * 3600 { return }
        await refreshEnabled()
    }

    var palette: Palette {
        let dark = appearance == "system" ? UITraitCollection.current.userInterfaceStyle != .light : appearance != "light"
        return Theme.palette(name: shell == "vizo" ? "violet" : theme, dark: dark)
    }

    func select(_ profile: Profile) {
        activeSeries = nil
        guideOffers.removeAll()
        refreshStatus = ""
        queue.removeAll()
        currentProfile = profile
        channels = channelMap[profile.id] ?? []
        movies = movieMap[profile.id] ?? []
        recent = recentMap[profile.id] ?? []
        if catalogReady, refreshMode != "manual", sources.contains(where: { $0.profileId == profile.id && $0.enabled && $0.refreshOnLaunch }) {
            Task { await refreshEnabled(launchOnly: true) }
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

    func editProfile(_ profile: Profile, current: String, name: String, replacement: String, remove: Bool) -> Bool {
        guard !profile.guest, profile.id == currentProfile?.id,
              let index = profiles.firstIndex(where: { $0.id == profile.id }),
              (profiles[index].pin ?? "").isEmpty || pinMatches(profiles[index], current) else { return false }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty { profiles[index].name = label }
        if remove { profiles[index].pin = nil }
        else if !replacement.isEmpty {
            profiles[index].pin = PinHash.make(replacement)
            if UserDefaults.standard.string(forKey: "autoProfile") == profile.id {
                UserDefaults.standard.removeObject(forKey: "autoProfile")
            }
        }
        currentProfile = profiles[index]
        save()
        return true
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
        guard let pid = currentProfile?.id, catalogReady else { return }
        let source = SourceRecord(id: "demo", profileId: pid, name: t("demo"), kind: "m3u", url: "demo", login: "", password: "", mac: "", serial: "", model: "MAG250", enabled: true, refreshOnLaunch: false, epgUrls: [])
        let parsed = await Task.detached { PlaylistParser.parse(Self.demoPlaylist) }.value
        guard currentProfile?.id == pid else { return }
        episodes.merge(parsed.episodes) { _, new in new }
        if let idx = sources.firstIndex(where: { $0.id == "demo" && $0.profileId == pid }) { sources[idx] = source }
        else { sources.append(source) }
        let existingChannels = channels
        let existingMovies = movies
        let combined = await Task.detached {
            (existingChannels.filter { $0.id.contains("|") } + parsed.channels,
             existingMovies.filter { $0.id.contains("|") } + parsed.movies)
        }.value
        guard currentProfile?.id == pid else { return }
        channels = combined.0
        movies = combined.1
        channelMap[pid] = channels
        movieMap[pid] = movies
        cacheEpisodes()
        let now = Date().timeIntervalSince1970
        let hour = floor(now / 3600) * 3600
        let previewGuide = parsed.channels.flatMap { channel in
            (-6...12).map { offset in
                let start = hour + Double(offset) * 3600
                return ProgrammeItem(id: "demo-" + channel.id + "-" + String(offset), channelId: channel.id,
                                     title: channel.name + " · " + String(offset + 7), start: start, stop: start + 3600, detail: "")
            }
        }
        let combinedGuide = await Task.detached { [programmes] in
            let all = programmes.filter { !$0.id.hasPrefix("demo-") } + previewGuide
            return (all, Dictionary(grouping: all, by: \.channelId))
        }.value
        guideIndex = combinedGuide.1
        programmes = combinedGuide.0
        await Task.detached { [catalog, programmes, keepDays] in
            catalog.replace(profile: pid, channels: combined.0, movies: combined.1)
            catalog.replaceProgrammes(programmes, keepDays: keepDays)
        }.value
        save()
    }

    nonisolated static let demoPlaylist = """
    #EXTM3U
    #EXTINF:-1 group-title="Эфир",Демо эфир
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 group-title="Эфир" catchup="shift",Демо архив
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 type="movie" group-title="Фильмы",Демо фильм
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 type="series" group-title="Сериалы",SlyX S01E01
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8?sample=1
    #EXTINF:-1 type="series" group-title="Сериалы",SlyX S01E02
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8?sample=2
    #EXTINF:-1 type="series" group-title="Сериалы",SlyX S02E01
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8?sample=3
    """

    func sourcesForCurrent() -> [SourceRecord] {
        guard let id = currentProfile?.id else { return [] }
        return sources.filter { $0.profileId == id }
    }

    private func sourceIssue(_ source: SourceRecord) -> String? {
        let others = sourcesForCurrent().filter { $0.id != source.id && $0.id != "demo" }
        if others.contains(where: {
            $0.kind == source.kind && $0.url == source.url && $0.login == source.login && $0.mac == source.mac
        }) { return t("duplicateSource") }
        if source.id != "demo", currentProfile?.guest == true,
           others.contains(where: { ($0.kind == "stalker") == (source.kind == "stalker") }) { return t("guestCapacity") }
        return nil
    }

    private var verified: (SourceRecord, ParsedPlaylist, Date)?
    @Published private(set) var checkedGroups: [String] = []
    func clearVerification() { verified = nil; checkedGroups = [] }
    private func equivalent(_ a: SourceRecord, _ b: SourceRecord) -> Bool {
        var changed = a
        changed.excludedGroups = b.excludedGroups
        changed.skipAdult = b.skipAdult
        return changed == b
    }

    func checkAndSave(_ source: SourceRecord, checkOnly: Bool = false) async -> String? {
        guard catalogReady, !loading, source.profileId == currentProfile?.id else { return t("retry") }
        if let issue = sourceIssue(source) { return issue }
        loading = true
        defer { loading = false }
        do {
            var saved = source
            if saved.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { saved.name = t(saved.kind) }
            if saved.kind == "stalker" && saved.mac.isEmpty { saved.mac = PinHash.randomMac() }
            let loaded: ParsedPlaylist
            if !checkOnly, let cached = verified, equivalent(cached.0, saved), cached.2 > Date() {
                loaded = cached.1
            } else {
                verified = nil
                loaded = try await loadSource(saved)
            }
            verified = nil
            guard (currentProfile?.id ?? "guest") == saved.profileId else { return t("cancel") }
            if loaded.channels.isEmpty && loaded.movies.isEmpty {
                return t("noContent")
            }
            if checkOnly {
                checkedGroups = await Task.detached {
                    Set(loaded.channels.map(\.group)).union(loaded.movies.map(\.group)).sorted()
                }.value
                verified = (saved, loaded, Date().addingTimeInterval(120))
                return nil
            }
            let excluded = Set(saved.excludedGroups ?? [])
            let skipAdult = saved.skipAdult == true
            let filtered = await Task.detached { () -> ParsedPlaylist in
                guard !excluded.isEmpty || skipAdult else { return loaded }
                var output = loaded
                func accept(_ name: String, _ group: String) -> Bool {
                    !excluded.contains(group) && (!skipAdult || !["18+", "xxx", "adult", "эрот", "ерот"].contains { (group + " " + name).matchesQuery($0) })
                }
                output.channels = loaded.channels.filter { (!skipAdult || !$0.locked) && accept($0.name, $0.group) }
                output.movies = loaded.movies.filter { accept($0.name, $0.group) }
                let keys = Set(output.channels.map(\.id))
                let shows = Set(output.movies.map(\.id))
                output.guide = loaded.guide.filter { keys.contains($0.channelId) }
                output.episodes = loaded.episodes.filter { shows.contains($0.key) }
                return output
            }.value
            guard currentProfile?.id == saved.profileId else { return t("cancel") }
            guard !filtered.channels.isEmpty || !filtered.movies.isEmpty else { return t("noContent") }
            if saved.id == "demo" && saved.url == "demo" { await loadDemo(); return nil }
            if let idx = sources.firstIndex(where: { $0.id == saved.id && $0.profileId == saved.profileId }) {
                sources[idx] = saved
            } else {
                sources.append(saved)
            }
            let profileId = saved.profileId
            let prefix = saved.id + "|"
            let oldChannels = channelMap[profileId] ?? []
            let oldMovies = movieMap[profileId] ?? []
            let preserveDemo = sourcesForCurrent().contains { $0.id == "demo" }
            let oldGuide = programmes
            let merged = await Task.detached {
                let prior = Dictionary(oldChannels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let kept = oldChannels.filter { !$0.id.hasPrefix(prefix) && (preserveDemo || $0.id.contains("|")) } + filtered.channels.map { ch in
                    var copy = ch
                    if let old = prior[ch.id] { copy.favorite = old.favorite; copy.hidden = old.hidden; copy.locked = ch.locked || old.locked }
                    return copy
                }
                let watched = Set(oldMovies.filter(\.watched).map(\.id))
                let movies = oldMovies.filter { !$0.id.hasPrefix(prefix) && (preserveDemo || $0.id.contains("|")) } + filtered.movies.map { item in
                    var copy = item
                    copy.watched = watched.contains(item.id)
                    return copy
                }
                let guide = oldGuide.filter { !$0.channelId.hasPrefix(prefix) } + filtered.guide
                let byChannel = Dictionary(grouping: guide, by: \.channelId)
                let missing = filtered.channels.contains { byChannel[$0.id] == nil }
                return (kept, movies, guide, byChannel, missing)
            }.value
            let (kept, moviesToStore, programmesToStore, indexed, missing) = merged
            guideOffers.removeAll { $0 == saved.id }
            if missing && currentProfile?.id == saved.profileId { guideOffers.append(saved.id) }
            guideIndex = indexed
            channelMap[saved.profileId] = kept
            movieMap[saved.profileId] = moviesToStore
            if currentProfile?.id == saved.profileId {
                channels = kept
                movies = moviesToStore
            }
            programmes = programmesToStore
            episodes = episodes.filter { !$0.key.hasPrefix(prefix) }
            episodes.merge(filtered.episodes) { _, new in new }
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

    func refreshEnabled(launchOnly: Bool = false) async {
        guard !loading, catalogReady, let pid = currentProfile?.id else { return }
        let targets = sourcesForCurrent().filter { $0.enabled && $0.id != "demo" && (!launchOnly || $0.refreshOnLaunch) }
        guard !targets.isEmpty else { refreshStatus = t("needSource"); return }
        if wifiOnly, !(await Task.detached { self.onWiFi() }.value) {
            refreshStatus = t("awaitWifi")
            note(refreshStatus)
            return
        }
        UserDefaults.standard.set(Date(), forKey: "lastRefresh." + pid)
        var successes = 0
        refreshStatus = ""
        refreshProgress = 0
        defer { refreshProgress = nil }
        for (i, source) in targets.enumerated() {
            guard currentProfile?.id == pid, !Task.isCancelled else { return }
            if await checkAndSave(source) == nil { successes += 1 }
            refreshProgress = Double(i + 1) / Double(targets.count)
        }
        if currentProfile?.id == pid { refreshStatus = t("refreshComplete") + " · " + String(successes) + "/" + String(targets.count) }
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
        skipOffer(source)
        let prefix = source.id + "|"
        sources.removeAll { $0.id == source.id && $0.profileId == source.profileId }
        if source.id == "demo" {
            channelMap[source.profileId]?.removeAll { !$0.id.contains("|") }
            movieMap[source.profileId]?.removeAll { !$0.id.contains("|") }
            catalog.delete(profile: source.profileId, prefix: "m3u:")
        }
        channelMap[source.profileId]?.removeAll { $0.id.hasPrefix(prefix) }
        movieMap[source.profileId]?.removeAll { $0.id.hasPrefix(prefix) }
        if source.profileId == currentProfile?.id {
            channels = channelMap[source.profileId] ?? []
            movies = movieMap[source.profileId] ?? []
        }
        programmes.removeAll { $0.channelId.hasPrefix(prefix) }
        guideIndex = guideIndex.filter { !$0.key.hasPrefix(prefix) }
        episodes = episodes.filter { !$0.key.hasPrefix(prefix) }
        cacheEpisodes()
        catalog.delete(profile: source.profileId, prefix: prefix)
        save()
    }

    func setEnabled(_ source: SourceRecord, _ enabled: Bool) {
        guard let idx = sources.firstIndex(where: { $0.id == source.id && $0.profileId == source.profileId }) else { return }
        sources[idx].enabled = enabled
        save()
    }

    func toggleFavorite(_ channel: ChannelItem) {
        guard let i = channels.firstIndex(where: { $0.id == channel.id }) else { return }
        channels[i].favorite.toggle()
        if let pid = currentProfile?.id {
            channelMap[pid] = channels
            catalog.updateFlags(profile: pid, channel: channels[i])
        }
        save()
    }

    func markWatched(_ movie: MovieItem) {
        guard let i = movies.firstIndex(where: { $0.id == movie.id }) else { return }
        movies[i].watched = true
        if let pid = currentProfile?.id {
            movieMap[pid] = movies
            catalog.watched(profile: pid, id: movie.id)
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

    func setProtection(_ item: ChannelItem, hidden: Bool, locked: Bool) {
        guard let pid = currentProfile?.id, let i = channels.firstIndex(where: { $0.id == item.id }) else { return }
        channels[i].hidden = hidden
        channels[i].locked = locked
        channelMap[pid] = channels
        catalog.updateFlags(profile: pid, channel: channels[i])
    }

    @Published private(set) var index = CatalogIndex()
    private var indexing: Task<Void, Never>?

    private func updateIndex() {
        indexing?.cancel()
        indexing = Task { [weak self] in
            guard let self, !Task.isCancelled, let profile = self.currentProfile?.id else { return }
            let channels = self.channels
            let movies = self.movies
            let sources = self.sourcesForCurrent()
            let hidden = Set(self.hiddenGroups)
            let next = await Task.detached(priority: .userInitiated) {
                CatalogIndex.build(channels: channels, movies: movies, sources: sources, hidden: hidden)
            }.value
            guard !Task.isCancelled, self.currentProfile?.id == profile else { return }
            self.index = next
        }
    }

    func visibleMovies() -> [MovieItem] { index.videos }
    func visibleChannels() -> [ChannelItem] { index.channels }

    func exportSources() -> Data? {
        let mine = sourcesForCurrent().filter { $0.url != "demo" }.map { s -> [String: String] in
            var fields = ["name": s.name, "kind": s.kind, "url": s.url, "login": s.login, "password": s.password, "mac": s.mac, "model": s.model, "serial": s.serial, "xmltv": s.epgUrls.joined(separator: ",")]
            fields["deviceId"] = s.deviceId
            fields["deviceId2"] = s.deviceId2
            fields["timezone"] = s.timezone
            fields["signature"] = s.signature
            fields["liveFormat"] = s.liveFormat
            fields["skipAdult"] = s.skipAdult == true ? "1" : "0"
            fields["excludedGroups"] = s.excludedGroups?.joined(separator: "\n")
            return fields
        }
        return try? JSONSerialization.data(withJSONObject: mine, options: [.prettyPrinted])
    }

    func importSources(_ data: Data) -> String {
        var added = 0
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: String]], let pid = currentProfile?.id else { return t("fileError") }
        for item in arr {
            guard let address = item["url"], let scheme = URL(string: address)?.scheme?.lowercased(), ["https","http"].contains(scheme) else { continue }
            var s = SourceRecord(id: UUID().uuidString, profileId: pid, name: item["name"] ?? t("sources"), kind: item["kind"] ?? "m3u", url: item["url"] ?? "", login: item["login"] ?? "", password: item["password"] ?? "", mac: item["mac"] ?? "", serial: item["serial"] ?? "", model: item["model"] ?? "MAG250", enabled: true, refreshOnLaunch: true, epgUrls: (item["xmltv"] ?? "").split(separator: ",").map(String.init))
            s.deviceId = item["deviceId"]
            s.deviceId2 = item["deviceId2"]
            s.signature = item["signature"]
            s.timezone = item["timezone"]
            s.liveFormat = item["liveFormat"]
            s.skipAdult = item["skipAdult"] == "1"
            s.excludedGroups = item["excludedGroups"]?.split(separator: "\n").map(String.init)
            guard ["m3u","xtream","stalker"].contains(s.kind), sourceIssue(s) == nil else { continue }
            sources.append(s)
            added += 1
        }
        save()
        return t("importSummary") + " · " + String(added) + "  " + t("notImported") + " · " + String(arr.count - added)
    }

    func positionKey(_ id: String) -> String { "position." + (currentProfile?.id ?? "") + "." + id }
    func episodeKey(_ id: String) -> String { "episode." + (currentProfile?.id ?? "") + "." + id }

    func clearGuide() {
        let ids = Set(channels.map(\.id))
        let list = programmes.filter { ids.contains($0.channelId) }
        catalog.clearGuide(ids: list.map(\.id))
        programmes.removeAll { ids.contains($0.channelId) }
        for id in ids { guideIndex.removeValue(forKey: id) }
    }

    func currentProgramme(_ id: String) -> ProgrammeItem? {
        let now = Date().timeIntervalSince1970
        return guideIndex[id]?.first { $0.start <= now && now < $0.stop }
    }

    private(set) var guideIndex: [String: [ProgrammeItem]] = [:]

    func episodes(for seriesId: String) -> [EpisodeItem] {
        (episodes[seriesId] ?? []).sorted { ($0.season, $0.number) < ($1.season, $1.number) }
    }

    private func core(_ source: SourceRecord, action: String, key: String = "", command: String = "", programme: ProgrammeItem? = nil) async throws -> String {
        var local = source
        if local.timezone?.isEmpty != false { local.timezone = TimeZone.current.identifier }
        if local.portalLanguage?.isEmpty != false { local.portalLanguage = language }
        let config = String(decoding: try JSONEncoder().encode(local), as: UTF8.self)
        let result = try await SlyxBridge.shared.provider(config: config, action: action, key: key,
            command: command, start: Int64(programme?.start ?? 0),
            duration: Int64(programme.map { $0.stop - $0.start } ?? 0),
            event: programme?.id.components(separatedBy: "|").last ?? "")
        guard !result.isEmpty else { throw URLError(.cannotParseResponse) }
        return result
    }

    func launchVideo(_ movie: MovieItem, episode: Bool, parent: MovieItem? = nil, after: String? = nil) async {
        var item = movie
        let profile = currentProfile?.id
        if let source = sourcesForCurrent().first(where: { movie.id.hasPrefix($0.id + "|") }) {
            guard source.enabled else { return }
            if source.kind == "stalker" {
                let key = String(movie.id.dropFirst(source.id.count + 1))
                do { item.url = try await core(source, action: episode ? "episode" : "movie", key: key, command: movie.url) }
                catch { errorText = human(error); return }
            }
        }
        guard profile == currentProfile?.id else { return }
        if let after, playingMovie?.id != after { return }
        if let parent { UserDefaults.standard.set(item.id, forKey: episodeKey(parent.id)) }
        activeSeries = parent
        playingMovie = item
    }

    func loadSeries(_ series: MovieItem) async {
        guard series.series, episodes[series.id]?.isEmpty != false,
              let source = sourcesForCurrent().first(where: { series.id.hasPrefix($0.id + "|") && $0.enabled }) else { return }
        let key = String(series.id.dropFirst(source.id.count + 1)).replacingOccurrences(of: "show:", with: "", options: .anchored)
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

    let previewPlayer = AVPlayer()
    private var previewURL: String?

    func canPreview(_ ch: ChannelItem) -> Bool {
        !ch.locked && !ch.hidden && !lockedGroups.contains(ch.group) && !hiddenGroups.contains(ch.group)
            && !needsSecondEngine(ch.url) && ch.url.lowercased().contains(".m3u8")
            && UserDefaults.standard.string(forKey: "engine") != "vlc" && !UserDefaults.standard.bool(forKey: "eq")
            && !UserDefaults.standard.bool(forKey: "noPreview")
    }

    func startPreview(_ channel: ChannelItem) {
        guard playing == nil && canPreview(channel), let media = URL(string: channel.url) else { return }
        if previewURL != channel.url {
            previewPlayer.replaceCurrentItem(with: AVPlayerItem(url: media))
            previewURL = channel.url
        }
        previewPlayer.isMuted = true
        previewPlayer.play()
    }

    func pausePreview() {
        if playing == nil { previewPlayer.pause() }
    }

    func preparedPlayer(_ stream: String) -> AVPlayer? {
        guard stream == previewURL, previewPlayer.currentItem?.status != .failed else { return nil }
        previewPlayer.isMuted = false
        return previewPlayer
    }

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
            var programme = programme
            if var event = programme {
                let shift = UserDefaults.standard.double(forKey: "archiveOffset") * 60
                event.start += shift
                event.stop += shift
                let days = ch.archiveDays ?? 0
                if !ch.catchup || (days > 0 && Date().timeIntervalSince1970 - event.start > Double(days) * 86400) {
                    errorText = t("archiveExpired")
                    return
                }
                programme = event
            }
            var selected = ch
            var stream = ch.url
            if let source, source.kind == "stalker" || (source.kind == "xtream" && programme != nil) {
                do {
                    stream = try await core(source, action: "link", key: String(ch.id.dropFirst(source.id.count + 1)), command: ch.url, programme: programme)
                } catch { errorText = human(error); return }
            } else if let programme {
                let kind = ch.archiveKind ?? ""
                stream = SlyxBridge.shared.archive(live: stream, kind: kind.isEmpty ? "SHIFT" : kind,
                    template: ch.archiveTemplate ?? "", start: Int64(programme.start),
                    length: Int64(programme.stop - programme.start), now: Int64(Date().timeIntervalSince1970))
                guard !stream.isEmpty else { errorText = t("archiveExpired"); return }
            }
            guard profile == currentProfile?.id else { return }
            selected.url = stream
            catchupURL = programme == nil ? nil : stream
            catchupTitle = programme?.title
            remember(ch)
            if playing?.url != stream || catchupURL != nil { previewPlayer.pause() }
            playing = selected
        }
    }
    var pendingProgramme: ProgrammeItem?

    private func loadSource(_ source: SourceRecord) async throws -> ParsedPlaylist {
        if source.url == "demo" && source.id == "demo" {
            return await Task.detached { PlaylistParser.parse(Self.demoPlaylist) }.value
        }
        var json: String?
        if source.kind != "m3u" { json = try await core(source, action: "catalog") }
        return try await buildCatalog(source, json: json)
    }

    nonisolated private func buildCatalog(_ source: SourceRecord, json: String?) async throws -> ParsedPlaylist {
        var parsed: ParsedPlaylist
        if let json {
            guard let decoded = PlaylistParser.decode(json) else { throw URLError(.cannotParseResponse) }
            parsed = decoded
        } else if source.url.hasPrefix("/") && !source.url.lowercased().hasSuffix(".gz") {
            let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: source.url))
            defer { try? file.close() }
            var stream = PlaylistStream()
            for try await line in file.bytes.lines { stream.add(line) }
            parsed = stream.finish()
        } else if let url = URL(string: source.url), ["http", "https"].contains(url.scheme ?? ""), url.pathExtension.lowercased() != "gz" {
            let (bytes, response) = try await URLSession.shared.bytes(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            var stream = PlaylistStream()
            for try await line in bytes.lines { stream.add(line) }
            parsed = stream.finish()
        } else {
            parsed = PlaylistParser.parse(try await fetchText(source.url))
        }
        return await normalizeCatalog(parsed, source: source)
    }

    nonisolated private func normalizeCatalog(_ input: ParsedPlaylist, source: SourceRecord) async -> ParsedPlaylist {
        var parsed = input
        let namespace = source.id + "|"
        for i in parsed.channels.indices { parsed.channels[i].id = namespace + parsed.channels[i].id }
        for i in parsed.movies.indices {
            let item = parsed.movies[i]
            parsed.movies[i].id = namespace + (item.series ? "show:" : "") + item.id
        }
        var groups: [String: [EpisodeItem]] = [:]
        for (id, items) in parsed.episodes {
            groups[namespace + "show:" + id] = items.map { item in
                var copy = item
                copy.id = namespace + item.id
                copy.seriesId = namespace + "show:" + id
                return copy
            }
        }
        parsed.episodes = groups
        for i in parsed.guide.indices {
            let event = parsed.guide[i]
            parsed.guide[i].channelId = namespace + event.channelId
            parsed.guide[i].id = namespace + event.channelId + "|" + String(event.start) + "|" + event.id
        }
        var usedURLs = Set<String>()
        let allGuideURLs = parsed.epg + source.epgUrls
        for epg in allGuideURLs {
            if epg.isEmpty || !usedURLs.insert(epg).inserted { continue }
            let scheme = URL(string: epg)?.scheme?.lowercased()
            if scheme != "http" && scheme != "https" { continue }
            let result = try? await fetchText(epg)
            if let xml = result {
                let batch = parseXmltv(xml, channels: parsed.channels)
                parsed.guide.append(contentsOf: batch)
            }
        }
        let offsetSeconds = UserDefaults.standard.double(forKey: "guideOffset") * 60
        for i in parsed.guide.indices {
            parsed.guide[i].start += offsetSeconds
            parsed.guide[i].stop += offsetSeconds
        }
        var seen = Set<String>()
        parsed.guide = parsed.guide.filter { seen.insert($0.channelId + "|" + String($0.start)).inserted }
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
        var lookup = [String: Set<String>]()
        for ch in channels {
            lookup[ch.name.lowercased(), default: []].insert(ch.id)
            if !ch.tvgId.isEmpty { lookup[ch.tvgId.lowercased(), default: []].insert(ch.id) }
            if let raw = ch.id.split(separator: "|").last {
                lookup[String(raw).lowercased(), default: []].insert(ch.id)
            }
        }
        let json = SlyxBridge.shared.xmlGuide(text: xml)
        guard let items = try? JSONDecoder().decode([ProgrammeItem].self, from: Data(json.utf8)) else { return [] }
        for event in items {
            guard let targets = lookup[event.channelId.lowercased()], event.stop > event.start else { continue }
            for channel in targets {
                var item = event
                item.channelId = channel
                item.id = channel + "-" + event.id
                out.append(item)
            }
        }
        return out
    }

    private func human(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet: return t("offline")
            case NSURLErrorTimedOut: return t("timeout")
            case NSURLErrorUserAuthenticationRequired: return t("auth")
            case NSURLErrorBadURL: return t("badAddress")
            case NSURLErrorCannotDecodeContentData: return t("decompress")
            default: return t("sourceError")
            }
        }
        return t("sourceError")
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
            let guide = catalog.programmes()
            return (channels, movies, guide, cached, Dictionary(grouping: guide, by: \.channelId))
        }.value
        episodes.merge(loaded.3 ?? [:]) { current, _ in current }
        channelMap = loaded.0
        movieMap = loaded.1
        guideIndex = loaded.4
        programmes = loaded.2
        catalogReady = true
        if let id = currentProfile?.id {
            channels = channelMap[id] ?? []
            movies = movieMap[id] ?? []
            if refreshMode != "manual" { await refreshEnabled(launchOnly: true) }
        }
    }

    private func fileURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("slyx-state.json")
    }
}
