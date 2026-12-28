// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if store.channels.isEmpty && store.movies.isEmpty {
                    Text(store.t("needSource")).foregroundStyle(store.palette.secondary).padding()
                    NavigationLink(store.t("sources")) { SourcesView() }
                        .accessibilityIdentifier("home-sources")
                    Button("Демо") { Task { await store.loadDemo() } }
                        .accessibilityIdentifier("load-demo")
                } else {
                    if let first = store.channels.first {
                        Button {
                            store.remember(first)
                            store.playing = first
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                LinearGradient(colors: [store.palette.accent.opacity(0.85), store.palette.bg], startPoint: .topTrailing, endPoint: .bottomLeading)
                                    .frame(height: 280)
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(first.group).font(.caption.weight(.semibold)).foregroundStyle(store.palette.live)
                                    Text(first.name).font(.largeTitle.bold()).foregroundStyle(.white)
                                    Text(store.t("continue")).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                                }
                                .padding()
                            }
                        }
                        .accessibilityIdentifier("home-banner")
                    }
                    Text(store.t("continue")).font(.headline).foregroundStyle(store.palette.text)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(store.recent.compactMap { id in store.channels.first { $0.id == id } }) { ch in
                                channelChip(ch)
                            }
                        }
                    }
                    ForEach(groups, id: \.self) { group in
                        Text(group).font(.headline).foregroundStyle(store.palette.text)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(store.visibleChannels().filter { $0.group == group }.prefix(20)) { ch in
                                    channelChip(ch)
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(store.palette.bg)
    }

    private var header: some View {
        HStack {
            Text(store.t("home")).font(.largeTitle.bold()).foregroundStyle(store.palette.text)
            Spacer()
            Button(store.t("settings")) { store.showSettings = true }.accessibilityIdentifier("home-settings")
        }
    }

    private var groups: [String] {
        Array(Set(store.visibleChannels().map(\.group))).sorted()
    }

    private func channelChip(_ ch: ChannelItem) -> some View {
        Button(ch.name) {
            store.remember(ch)
            store.playing = ch
        }
        .padding(10)
        .background(store.palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("channel-\(ch.id)")
    }
}

struct LiveView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""
    @State private var group = ""
    @State private var sort = "default"
    @State private var preview: ChannelItem?

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(store.t("live")).font(.title.bold()).foregroundStyle(store.palette.text)
                Spacer()
                Button(store.t("sources")) { store.showSettings = true }.accessibilityIdentifier("open-live-settings")
            }
            .padding(.horizontal)
            TextField(store.t("search"), text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
                .accessibilityIdentifier("live-search")
            Picker("sort", selection: $sort) {
                Text("По умолчанию").tag("default")
                Text("По имени").tag("name")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    chip(store.t("all"), "")
                    chip(store.t("favorites"), "__fav")
                    chip(store.t("recent"), "__recent")
                    ForEach(Array(Set(store.visibleChannels().map(\.group))).sorted(), id: \.self) { g in chip(g, g) }
                }
                .padding(.horizontal)
            }
            if let preview {
                Text(preview.name).foregroundStyle(store.palette.secondary).padding(.horizontal)
                    .accessibilityIdentifier("channel-preview")
            }
            List(filtered) { ch in
                Button {
                    preview = ch
                    if ch.locked || store.lockedGroups.contains(ch.group) {
                        store.pendingLocked = ch
                    } else {
                        store.remember(ch)
                        store.playing = ch
                    }
                } label: {
                    HStack {
                        Text(ch.name).foregroundStyle(store.palette.text)
                        Spacer()
                        if ch.favorite { Image(systemName: "star.fill").foregroundStyle(store.palette.accent) }
                        if ch.catchup { Text(store.t("archive")).font(.caption).foregroundStyle(store.palette.live) }
                    }
                }
                .accessibilityIdentifier("live-\(ch.id)")
                .swipeActions {
                    Button(store.t("favorites")) { store.toggleFavorite(ch) }
                }
            }
            .listStyle(.plain)
        }
        .background(store.palette.bg)
    }

    private var filtered: [ChannelItem] {
        var list = store.visibleChannels()
        if group == "__fav" { list = list.filter(\.favorite) }
        if group == "__recent" { list = store.recent.compactMap { id in list.first { $0.id == id } } }
        else if !group.isEmpty { list = list.filter { $0.group == group } }
        if !query.isEmpty { list = list.filter { $0.name.localizedCaseInsensitiveContains(query) } }
        if sort == "name" { list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
        return list
    }

    private func chip(_ title: String, _ value: String) -> some View {
        Button(title) { group = value }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(group == value ? store.palette.accent : store.palette.card)
            .foregroundStyle(group == value ? .white : store.palette.text)
            .clipShape(Capsule())
    }
}

struct GuideView: View {
    @EnvironmentObject var store: AppStore
    @State private var dayOffset = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.t("guide")).font(.title.bold()).foregroundStyle(store.palette.text).padding(.horizontal)
            timeline
            if store.programmes.isEmpty {
                Text(store.t("empty")).foregroundStyle(store.palette.secondary).padding()
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(rows, id: \.channel.id) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.channel.name).font(.headline).foregroundStyle(store.palette.text)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(row.items) { programme in
                                            programmeCell(programme, channel: row.channel)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
            }
        }
        .background(store.palette.bg)
    }

    private var timeline: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(0..<24, id: \.self) { hour in
                    Text(String(format: "%02d:00", hour))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(store.palette.secondary)
                        .frame(width: 64, alignment: .leading)
                }
            }
            .padding(.horizontal)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide-timeline")
    }

    private var rows: [(channel: ChannelItem, items: [ProgrammeItem])] {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(dayOffset) * 86400).timeIntervalSince1970
        let end = start + 86400
        return store.visibleChannels().compactMap { channel in
            let items = store.programmes.filter { $0.channelId == channel.id && $0.stop > start && $0.start < end }
            return items.isEmpty ? nil : (channel, items)
        }
    }

    private func programmeCell(_ programme: ProgrammeItem, channel: ChannelItem) -> some View {
        let past = programme.stop < Date().timeIntervalSince1970
        return Button {
            if past && channel.catchup {
                store.catchupURL = catchupURL(channel.url, start: programme.start, stop: programme.stop)
                store.catchupTitle = programme.title
                store.playing = channel
            } else {
                store.playing = channel
            }
        } label: {
            VStack(alignment: .leading) {
                Text(programme.title).font(.caption).lineLimit(2)
                Text(time(programme.start)).font(.caption2)
                if past && channel.catchup { Text(store.t("archive")).font(.caption2) }
            }
            .padding(8)
            .frame(width: 140, alignment: .leading)
            .background(store.palette.card)
            .foregroundStyle(store.palette.text)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityIdentifier("guide-\(programme.id)")
    }

    private func time(_ t: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t))
    }
}

func catchupURL(_ base: String, start: Double, stop: Double) -> String {
    let sep = base.contains("?") ? "&" : "?"
    return "\(base)\(sep)utc=\(Int(start))&lutc=\(Int(stop))"
}

struct LibraryView: View {
    @EnvironmentObject var store: AppStore
    var series: Bool
    @State private var opened: MovieItem?

    var body: some View {
        VStack(alignment: .leading) {
            Text(series ? store.t("series") : store.t("movies")).font(.title.bold()).foregroundStyle(store.palette.text).padding()
            let items = store.movies.filter { $0.series == series }
            if items.isEmpty {
                Text(store.t("empty")).foregroundStyle(store.palette.secondary).padding()
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))]) {
                        ForEach(items) { item in
                            Button {
                                opened = item
                            } label: {
                                VStack {
                                    RoundedRectangle(cornerRadius: 8).fill(store.palette.card).frame(height: 140)
                                    Text(item.name).font(.caption).foregroundStyle(store.palette.text).lineLimit(2)
                                }
                            }
                            .accessibilityIdentifier("movie-\(item.id)")
                        }
                    }
                    .padding()
                }
            }
        }
        .background(store.palette.bg)
        .sheet(item: $opened) { item in
            SeriesDetail(item: item, series: series)
                .environmentObject(store)
        }
    }
}

struct SeriesDetail: View {
    @EnvironmentObject var store: AppStore
    let item: MovieItem
    let series: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.name).font(.title.bold())
                Text(item.plot.isEmpty ? item.group : item.plot)
                if !series {
                    Button(store.t("continue")) { store.playingMovie = item }
                        .accessibilityIdentifier("play-movie")
                }
                Button(store.t("watched")) { store.markWatched(item) }
                    .accessibilityIdentifier("mark-watched")
                if series {
                    let list = store.episodes(for: item.id)
                    if list.isEmpty {
                        Text(store.t("empty")).foregroundStyle(.secondary)
                    }
                    ForEach(list) { episode in
                        Button("S\(episode.season)E\(episode.number) \(episode.title)") {
                            store.playingMovie = MovieItem(id: episode.id, name: episode.title, group: item.group, url: episode.url, poster: item.poster, plot: item.plot, series: false, watched: false, position: 0)
                        }
                        .accessibilityIdentifier("episode-\(episode.id)")
                    }
                    if let next = list.first {
                        Button(store.t("next")) {
                            store.playingMovie = MovieItem(id: next.id, name: next.title, group: item.group, url: next.url, poster: item.poster, plot: "", series: false, watched: false, position: 0)
                        }
                        .accessibilityIdentifier("next-episode")
                    }
                }
            }
            .padding()
        }
        .task { if series { await store.loadSeries(item) } }
    }
}

struct SearchView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""

    var body: some View {
        VStack {
            TextField(store.t("search"), text: $query)
                .textFieldStyle(.roundedBorder)
                .padding()
                .accessibilityIdentifier("global-search")
            List {
                ForEach(store.visibleChannels().filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { ch in
                    Button(ch.name) { store.playing = ch }
                }
                ForEach(store.movies.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { m in
                    Button(m.name) { store.playingMovie = m }
                }
            }
        }
        .background(store.palette.bg)
    }
}

struct SourcesView: View {
    @EnvironmentObject var store: AppStore
    @State private var editing: SourceRecord?
    @State private var message: String?

    var body: some View {
        List {
            ForEach(store.sourcesForCurrent()) { source in
                VStack(alignment: .leading) {
                    Text(source.name).font(.headline)
                    Text(source.enabled ? store.t("enabled") : store.t("cancel")).font(.caption)
                    HStack {
                        Button(store.t("refresh")) { Task { message = await store.checkAndSave(source) } }
                            .accessibilityIdentifier("refresh-source")
                        Button(store.t("add")) { editing = source }
                            .accessibilityIdentifier("edit-source")
                        Button(source.enabled ? store.t("enabled") : store.t("cancel")) { store.setEnabled(source, !source.enabled) }
                            .accessibilityIdentifier("toggle-source")
                        Button(store.t("delete"), role: .destructive) { store.deleteSource(source) }
                            .accessibilityIdentifier("delete-source")
                    }
                }
            }
            Button(store.t("add")) {
                editing = SourceRecord(id: UUID().uuidString, profileId: store.currentProfile?.id ?? "guest", name: "", kind: "m3u", url: "", login: "", password: "", mac: "", serial: "", model: "MAG250", enabled: true, refreshOnLaunch: true, epgUrls: [])
            }
            .accessibilityIdentifier("add-source")
        }
        .navigationTitle(store.t("sources"))
        .sheet(item: $editing) { source in
            SourceEditor(source: source) { editing = nil }
                .environmentObject(store)
        }
        .alert(store.t("error"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }
}

struct SourceEditor: View {
    @EnvironmentObject var store: AppStore
    @State var source: SourceRecord
    var onClose: () -> Void
    @State private var status: String?
    @State private var importing = false

    var body: some View {
        NavigationStack {
            Form {
                TextField(store.t("name"), text: $source.name).accessibilityIdentifier("source-name")
                Picker(store.t("sources"), selection: $source.kind) {
                    Text(store.t("m3u")).tag("m3u")
                    Text(store.t("xtream")).tag("xtream")
                    Text(store.t("stalker")).tag("stalker")
                }
                .accessibilityIdentifier("source-kind")
                TextField(source.kind == "m3u" ? store.t("url") : source.kind == "xtream" ? store.t("server") : store.t("portal"), text: $source.url)
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("source-url")
                if source.kind != "m3u" {
                    TextField(store.t("login"), text: $source.login).accessibilityIdentifier("source-login")
                    SecureField(store.t("password"), text: $source.password)
                }
                if source.kind == "stalker" {
                    TextField(store.t("mac"), text: $source.mac).accessibilityIdentifier("source-mac")
                    Button("MAC") { source.mac = randomMac() }.accessibilityIdentifier("generate-mac")
                    TextField(store.t("model"), text: $source.model)
                    TextField("Serial", text: $source.serial)
                }
                if source.kind == "m3u" {
                    Button(store.t("file")) { importing = true }.accessibilityIdentifier("source-file")
                }
                Toggle(store.t("enabled"), isOn: $source.enabled)
                Toggle(store.t("refresh"), isOn: $source.refreshOnLaunch)
                if let status { Text(status).foregroundStyle(.red) }
                Button(store.t("check")) {
                    Task { status = await store.checkAndSave(source) ?? "OK" }
                }
                .accessibilityIdentifier("source-check")
                Button(store.t("save")) {
                    Task {
                        let err = await store.checkAndSave(source)
                        status = err
                        if err == nil { onClose() }
                    }
                }
                .accessibilityIdentifier("source-save")
            }
            .navigationTitle(store.t("sources"))
            .toolbar { Button(store.t("cancel"), action: onClose) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                if case .success(let url) = result {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let dest = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                        .appendingPathComponent("imports", isDirectory: true)
                    try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                    let copy = dest.appendingPathComponent(url.lastPathComponent)
                    try? FileManager.default.removeItem(at: copy)
                    if (try? FileManager.default.copyItem(at: url, to: copy)) != nil {
                        source.url = copy.path
                        source.name = source.name.isEmpty ? url.lastPathComponent : source.name
                    } else {
                        status = "Не удалось прочитать выбранный файл."
                    }
                }
            }
        }
    }

    private func randomMac() -> String {
        PinHash.randomMac()
    }
}
