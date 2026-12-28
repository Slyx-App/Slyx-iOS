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
                    Button(store.t("demo")) { Task { await store.loadDemo() } }
                        .accessibilityIdentifier("load-demo")
                } else {
                    if let first = store.visibleChannels().first {
                        Button {
                            store.openChannel(first)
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
                            ForEach(store.recent.compactMap { id in store.visibleChannels().first { $0.id == id } }) { ch in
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
            store.openChannel(ch)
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
                Text(store.t("standard")).tag("default")
                Text(store.t("byName")).tag("name")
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
                    store.openChannel(ch)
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
    @State private var anchor = Date()
    @State private var query = ""
    @State private var archive = false
    private let hour: CGFloat = 172

    var body: some View {
        let start = floor(anchor.timeIntervalSince1970 / 3600) * 3600
        let now = Date().timeIntervalSince1970
        let channels = store.visibleChannels().filter { (!archive || $0.catchup) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
        VStack(spacing: 10) {
            HStack {
                Text(store.t("guide")).font(.title2.bold())
                Spacer()
                Button(store.t("archive")) {
                    archive.toggle()
                    anchor = Date().addingTimeInterval(archive ? -10800 : 0)
                }.accessibilityIdentifier("guide-archive")
            }
            TextField(store.t("search"), text: $query).textFieldStyle(.roundedBorder)
            HStack {
                Button { anchor.addTimeInterval(-10800) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel(store.t("prev")).accessibilityIdentifier("guide-prev")
                Spacer()
                Button(anchor.formatted(date: .abbreviated, time: .shortened)) { anchor = Date(); archive = false }
                    .accessibilityIdentifier("guide-now")
                Spacer()
                Button { anchor.addTimeInterval(10800) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel(store.t("next")).accessibilityIdentifier("guide-next")
            }.buttonStyle(.bordered)
            if channels.isEmpty { Text(store.t("empty")) }
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        ForEach(0..<6, id: \.self) { i in
                            Text(Date(timeIntervalSince1970: start + Double(i) * 3600), style: .time)
                                .font(.caption.monospacedDigit()).frame(width: hour, alignment: .leading)
                        }
                    }.padding(.leading, 110)
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(channels) { ch in
                                HStack(spacing: 0) {
                                    Button(ch.name) { store.openChannel(ch) }
                                        .font(.caption.bold()).lineLimit(3).frame(width: 110, alignment: .leading)
                                    timeline(ch, start, now)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .foregroundStyle(store.palette.text)
        .background(store.palette.bg)
        .accessibilityIdentifier("guide-timeline")
    }

    private func timeline(_ ch: ChannelItem, _ start: Double, _ now: Double) -> some View {
        let end = start + 21600
        let list = (store.guideIndex[ch.id] ?? []).filter { $0.stop > start && $0.start < end && (!archive || $0.stop <= now) }
        return ZStack(alignment: .leading) {
            if list.isEmpty { Text(store.t("empty")).font(.caption).foregroundStyle(store.palette.secondary) }
            ForEach(list) { item in
                let left = max(start, item.start)
                let width = CGFloat((min(end, item.stop) - left) / 3600) * hour
                let past = item.stop <= now
                Button { store.openChannel(ch, programme: past ? item : nil) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.caption.bold()).lineLimit(2)
                        Text(Date(timeIntervalSince1970: item.start), style: .time).font(.caption2)
                    }
                    .padding(5)
                    .frame(width: max(1, width - 2), height: 66, alignment: .leading)
                    .background(item.start <= now && !past ? store.palette.accent.opacity(0.55) : store.palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(item.start > now || (past && !ch.catchup))
                .accessibilityIdentifier("guide-" + item.id)
                .offset(x: CGFloat((left - start) / 3600) * hour)
            }
            if now >= start && now < end {
                Rectangle().fill(store.palette.live).frame(width: 2, height: 68)
                    .offset(x: CGFloat((now - start) / 3600) * hour).allowsHitTesting(false)
            }
        }.frame(width: hour * 6, height: 68, alignment: .leading)
    }
}

func archiveURL(_ base: String, start: Double, stop: Double) -> String {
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
    @Environment(\.dismiss) private var dismiss

    private func launch(_ movie: MovieItem) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { store.playingMovie = movie }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.name).font(.title.bold())
                Text(item.plot.isEmpty ? item.group : item.plot)
                if !series {
                    Button(store.t("continue")) { launch(item) }
                        .accessibilityIdentifier("play-movie")
                }
                Button(store.t("watched")) { store.markWatched(item) }
                    .accessibilityIdentifier("mark-watched")
                if series {
                    let list = store.episodes(for: item.id)
                    if list.isEmpty {
                        Text(store.t("empty")).foregroundStyle(.secondary)
                    }
                    ForEach(Set(list.map(\.season)).sorted(), id: \.self) { season in
                        Text(store.t("season") + " " + String(season)).font(.headline)
                        ForEach(list.filter { $0.season == season }) { episode in
                        Button("S\(episode.season)E\(episode.number) \(episode.title)") {
                            UserDefaults.standard.set(episode.id, forKey: store.episodeKey(item.id))
                            launch(MovieItem(id: episode.id, name: episode.title, group: item.group, url: episode.url, poster: item.poster, plot: item.plot, series: false, watched: false, position: 0))
                        }
                        .accessibilityIdentifier("episode-\(episode.id)")
                    }
                    }
                    let last = UserDefaults.standard.string(forKey: store.episodeKey(item.id))
                    let index = list.firstIndex { $0.id == last } ?? -1
                    if let next = list.dropFirst(index + 1).first {
                        Button(store.t("next")) {
                            UserDefaults.standard.set(next.id, forKey: store.episodeKey(item.id))
                            launch(MovieItem(id: next.id, name: next.title, group: item.group, url: next.url, poster: item.poster, plot: "", series: false, watched: false, position: 0))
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
                    Button(ch.name) { store.openChannel(ch) }
                }
                ForEach(store.movies.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { m in
                    NavigationLink(m.name) { SeriesDetail(item: m, series: m.series) }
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
                    Text(source.enabled ? store.t("enabled") : store.t("disabled")).font(.caption)
                    HStack {
                        Button(store.t("refresh")) { Task { message = await store.checkAndSave(source) } }
                            .accessibilityIdentifier("refresh-source")
                        Button(store.t("edit")) { editing = source }
                            .accessibilityIdentifier("edit-source")
                        Button(source.enabled ? store.t("enabled") : store.t("disabled")) { store.setEnabled(source, !source.enabled) }
                            .accessibilityIdentifier("toggle-source")
                        Button(store.t("delete"), role: .destructive) { store.deleteSource(source) }
                            .accessibilityIdentifier("delete-source")
                    }
                }
            }
            .buttonStyle(.borderless)
            Button(store.t("add")) {
                editing = SourceRecord(id: UUID().uuidString, profileId: store.currentProfile?.id ?? "guest", name: "", kind: "m3u", url: "", login: "", password: "", mac: "", serial: "", model: "MAG250", enabled: true, refreshOnLaunch: true, epgUrls: [])
            }
            .accessibilityIdentifier("add-source")
        }
        .navigationTitle(store.t("sources")).navigationBarTitleDisplayMode(.inline)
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
                TextField("XMLTV", text: Binding(get: { source.epgUrls.joined(separator: ",") }, set: { source.epgUrls = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } })).textInputAutocapitalization(.never).accessibilityIdentifier("source-epg")
                Toggle(store.t("enabled"), isOn: $source.enabled)
                Toggle(store.t("refresh"), isOn: $source.refreshOnLaunch)
                if let status { Text(status).foregroundStyle(.red) }
                Button(store.t("check")) {
                    if source.kind == "stalker" && source.mac.isEmpty { source.mac = randomMac() }
                    Task { status = await store.checkAndSave(source, checkOnly: true) ?? "OK" }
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
            .navigationTitle(store.t("sources")).navigationBarTitleDisplayMode(.inline)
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
                        status = store.t("fileError")
                    }
                }
            }
        }
    }

    private func randomMac() -> String {
        PinHash.randomMac()
    }
}
