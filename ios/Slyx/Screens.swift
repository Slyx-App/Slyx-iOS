// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let visible = store.visibleChannels()
        let byGroup = Dictionary(grouping: visible, by: \.group)
        let byID = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header
                if visible.isEmpty { QuickSections() }
                if store.loading || !store.catalogReady { ProgressView() }
                if store.catalogReady && visible.isEmpty && store.visibleMovies().isEmpty {
                    Text(store.t("needSource")).foregroundStyle(store.palette.secondary).padding()
                    NavigationLink(store.t("sources")) { SourcesView() }
                        .accessibilityIdentifier("home-sources")
                    Button(store.t("demo")) { Task { await store.loadDemo() } }
                        .accessibilityIdentifier("load-demo")
                } else {
                    if let first = visible.first {
                        Button {
                            store.openChannel(first)
                        } label: {
                            HomeHero(channel: first)
                        }
                        .accessibilityIdentifier("home-banner")
                    }
                    if !visible.isEmpty { QuickSections() }
                    if !store.recent.isEmpty {
                    Text(store.t("continue")).font(.headline).foregroundStyle(store.palette.text)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(store.recent.compactMap { id in byID[id] }) { ch in
                                channelChip(ch)
                            }
                        }
                    }
                    }
                    ForEach([false,true], id: \.self) { shows in
                        let titles = Array(store.visibleMovies().lazy.filter { $0.series == shows }.prefix(16))
                        if !titles.isEmpty {
                            Text(store.t(shows ? "series" : "movies")).font(.headline)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack {
                                    ForEach(titles) { item in
                                        NavigationLink { SeriesDetail(item: item, series: shows) } label: {
                                            VStack(alignment: .leading) {
                                                PosterCard(label: item.name, art: item.poster)
                                                Text(item.name).font(.caption).lineLimit(1)
                                            }.frame(width: 158)
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    ForEach(byGroup.keys.sorted(), id: \.self) { group in
                        Text(group).font(.headline).foregroundStyle(store.palette.text)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach((byGroup[group] ?? []).prefix(20)) { ch in
                                    channelChip(ch)
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(CanvasBackground())
    }

    private var header: some View { SectionHeader(name: "home") }

    private func channelChip(_ ch: ChannelItem) -> some View {
        Button { store.openChannel(ch) } label: {
            VStack(alignment: .leading) {
                PosterCard(label: ch.name, art: ch.logo)
                Text(ch.name).font(.caption).lineLimit(1)
            }.frame(width: 158)
        }.buttonStyle(.plain)
        .accessibilityIdentifier("channel-\(ch.id)")
    }
}

struct LiveView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""
    @State private var group = ""
    @State private var sort = "default"
    @AppStorage("tiles") private var tiles = false
    @AppStorage("vizoRows") private var rows = false
    @AppStorage("vizoBorder") private var borders = true
    @AppStorage("vizoArt") private var art = true
    @AppStorage("vizoGroups") private var groups = true
    @State private var preview: ChannelItem?
    @State private var schedule: ChannelItem?
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        VStack(alignment: .leading) {
            SectionHeader(name: "live").padding(.horizontal)
            TextField(store.t("search"), text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
                .accessibilityIdentifier("live-search")
            Picker(store.t("sort"), selection: $sort) {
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
                    if store.shell != "vizo" || groups { ForEach(Array(Set(store.visibleChannels().map(\.group))).sorted(), id: \.self) { g in chip(g, g) } }
                }
                .padding(.horizontal)
            }
            if let current = preview ?? filtered.first, store.mode != "lite", !store.showSettings, heightClass != .compact, store.canPreview(current) {
                OnAirPreview(channel: current).padding(.horizontal, 12)
                    .onChange(of: store.playing) { if $0 == nil { store.startPreview(current) } }
            }
            if (store.shell == "vizo" ? !rows : tiles) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: store.shell == "vizo" ? 164 : 118))]) {
                        ForEach(filtered) { ch in
                            Button {
                                preview = ch
                                store.openChannel(ch)
                            } label: {
                                VStack(alignment: .leading) {
                                    StationIcon(channel: ch)
                                    Text(ch.name).bold().lineLimit(2)
                                    ProgrammeSummary(channel: ch)
                                }.padding(10).frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
                                .background { if store.shell == "vizo" && art { AsyncImage(url: URL(string: ch.logo)) { image in image.resizable().scaledToFit().opacity(0.18) } placeholder: { Color.clear } } }
                                .background(store.palette.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(borders ? 0.23 : 0)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("live-" + ch.id)
                            .contextMenu {
                                Button(store.t("favorites")) { store.toggleFavorite(ch) }
                                Button(store.t("program")) { schedule = ch }
                            }
                        }
                    }.padding(.horizontal)
                }
            } else {
            List(filtered) { ch in
                Button {
                    preview = ch
                    store.openChannel(ch)
                } label: {
                    HStack {
                        StationIcon(channel: ch)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(ch.name).font(.headline).foregroundStyle(store.palette.text)
                            ProgrammeSummary(channel: ch)
                        }
                        Spacer()
                        if ch.favorite { Image(systemName: "star.fill").foregroundStyle(store.palette.accent) }
                        if ch.catchup { Text(store.t("archive")).font(.caption).foregroundStyle(store.palette.live) }
                    }
                }
                .listRowBackground(store.palette.card.opacity(0.68))
                .accessibilityIdentifier("live-\(ch.id)")
                .swipeActions {
                    Button(store.t("favorites")) { store.toggleFavorite(ch) }
                    Button(store.t("program")) { schedule = ch }.tint(.indigo)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            }
        }
        .sheet(item: $schedule) { ch in NavigationStack { StationSchedule(channel: ch) } }
        .background(CanvasBackground())
    }

    private var filtered: [ChannelItem] {
        var list = store.visibleChannels()
        if group == "__fav" { list = list.filter(\.favorite) }
        else if group == "__recent" { list = store.recent.compactMap { id in list.first { $0.id == id } } }
        else if !group.isEmpty { list = list.filter { $0.group == group } }
        if !query.isEmpty { list = list.filter { $0.name.matchesQuery(query) } }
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
    @State private var schedule: ChannelItem?
    @State private var filter = ""
    private let hour: CGFloat = 172

    var body: some View {
        let start = floor(anchor.timeIntervalSince1970 / 3600) * 3600
        let now = Date().timeIntervalSince1970
        let channels = filteredChannels()
        let currentDate = Date(timeIntervalSince1970: start)
        VStack(spacing: 10) {
            SectionHeader(name: "guide")
            HStack {
                if let current = channels.first {
                    StationIcon(channel: current)
                    VStack(alignment: .leading) { Text(current.name).font(.caption.bold()); ProgrammeSummary(channel: current) }
                }
                Spacer()
                Button(store.t("archive")) {
                    archive.toggle()
                    anchor = Date().addingTimeInterval(archive ? -10800 : 0)
                }.accessibilityIdentifier("guide-archive")
            }
            TextField(store.t("search"), text: $query).textFieldStyle(.roundedBorder)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(["favorites","recent","all"], id: \.self) { key in
                        Button(store.t(key)) { filter = key }.buttonStyle(.bordered).tint(filter == key ? .cyan : store.palette.secondary)
                    }
                    DatePicker("", selection: $anchor, displayedComponents: .date).labelsHidden().accessibilityLabel(store.t("guide"))
                }
            }
            HStack {
                Button { anchor.addTimeInterval(-10800) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel(store.t("prev")).accessibilityIdentifier("guide-prev")
                Spacer()
                Button(currentDate.formatted(date: .abbreviated, time: .shortened)) { anchor = Date(); archive = false }
                    .accessibilityIdentifier("guide-now")
                Spacer()
                Button { anchor.addTimeInterval(10800) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel(store.t("forward")).accessibilityIdentifier("guide-next")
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
                                    Button(ch.name) { schedule = ch }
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
        .background(CanvasBackground())
        .sheet(item: $schedule) { ch in NavigationStack { StationSchedule(channel: ch) } }
    }

    private func filteredChannels() -> [ChannelItem] {
        let recent = Set(store.recent)
        return store.visibleChannels().filter { ch in
            if archive && !ch.catchup { return false }
            if filter == "favorites" && !ch.favorite { return false }
            if filter == "recent" && !recent.contains(ch.id) { return false }
            return ch.name.matchesQuery(query) || store.guideIndex[ch.id]?.contains { $0.title.matchesQuery(query) } == true
        }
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
                Button {
                    if item.start > now { schedule = ch } else { store.openChannel(ch, programme: past ? item : nil) }
                } label: {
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
                .disabled(past && !ch.catchup)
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

struct LibraryView: View {
    @EnvironmentObject var store: AppStore
    var series: Bool
    @State private var opened: MovieItem?
    @State private var group = ""
    @State private var search = ""

    private func filtered(_ all: [MovieItem]) -> [MovieItem] {
        let values = all.filter { (group == "" || group == "__new" || $0.group == group) && $0.name.matchesQuery(search) }
        return group == "__new" ? Array(values.suffix(100).reversed()) : values
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text(series ? store.t("series") : store.t("movies")).font(.title.bold()).foregroundStyle(store.palette.text).padding()
            let all = store.visibleMovies().filter { $0.series == series }
            TextField(store.t("search"), text: $search).textFieldStyle(.roundedBorder).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Button(store.t(series ? "series" : "movies")) { group = "" }
                    Button(store.t("latest")) { group = "__new" }
                    ForEach(Set(all.map(\.group)).sorted(), id: \.self) { category in
                        Button(category) { group = category }
                    }
                }.buttonStyle(.bordered).padding(.horizontal)
            }
            let items = filtered(all)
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
                                    AsyncImage(url: URL(string: item.poster)) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        ZStack { spectrum; Text(String(item.name.prefix(1))).font(.largeTitle.bold()).foregroundStyle(.white) }
                                    }.frame(height: 162).clipShape(RoundedRectangle(cornerRadius: 14))
                                    Text((item.watched ? "✓ " : "") + item.name).font(.caption).foregroundStyle(store.palette.text).lineLimit(2)
                                }
                            }
                            .accessibilityIdentifier("movie-\(item.id)")
                        }
                    }
                    .padding()
                }
            }
        }
        .background(CanvasBackground())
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
        Task { try? await Task.sleep(nanoseconds: 450_000_000); await store.launchVideo(movie, episode: series, parent: series ? item : nil) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !item.poster.isEmpty { AsyncImage(url: URL(string: item.poster)) { image in image.resizable().scaledToFit() } placeholder: { ProgressView() }.frame(maxHeight: 290).clipShape(RoundedRectangle(cornerRadius: 16)) }
                Text(item.name).font(.title.bold())
                Text(item.plot.isEmpty ? item.group : item.plot)
                if !series {
                    Button(store.t("continue")) { launch(item) }
                        .accessibilityIdentifier("play-movie")
                    DownloadButton(movie: item)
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
                            launch(MovieItem(id: episode.id, name: "S\(episode.season)E\(episode.number) " + episode.title, group: item.group, url: episode.url, poster: item.poster, plot: item.plot, series: false, watched: false, position: 0))
                        }
                        .accessibilityIdentifier("episode-\(episode.id)")
                    }
                    }
                    let last = UserDefaults.standard.string(forKey: store.episodeKey(item.id))
                    let index = list.firstIndex { $0.id == last } ?? -1
                    if index >= 0 {
                        let current = list[index]
                        Button(store.t("continue") + " · " + current.title) {
                            launch(MovieItem(id: current.id, name: "S" + String(current.season) + "E" + String(current.number) + " " + current.title,
                                             group: item.group, url: current.url, poster: item.poster, plot: item.plot,
                                             series: false, watched: false, position: 0))
                        }.accessibilityIdentifier("resume-episode")
                    }
                    if let next = list.dropFirst(index + 1).first {
                        Button(store.t("next")) {
                            launch(MovieItem(id: next.id, name: "S\(next.season)E\(next.number) " + next.title, group: item.group, url: next.url, poster: item.poster, plot: "", series: false, watched: false, position: 0))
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
                ForEach(store.visibleChannels().filter { query.isEmpty || $0.name.matchesQuery(query) }) { ch in
                    Button(ch.name) { store.openChannel(ch) }
                }
                ForEach(store.visibleMovies().filter { query.isEmpty || $0.name.matchesQuery(query) }) { m in
                    NavigationLink(m.name) { SeriesDetail(item: m, series: m.series) }
                }
            }
        }
        .background(CanvasBackground())
    }
}

struct SourcesView: View {
    @EnvironmentObject var store: AppStore
    @State private var editing: SourceRecord?
    @State private var message: String?

    var body: some View {
        List {
            if store.currentProfile?.guest == true { Text(store.t("guestCapacity")).font(.footnote) }
            ForEach(store.sourcesForCurrent()) { source in
                VStack(alignment: .leading) {
                    Text(source.name).font(.headline)
                    Text(source.enabled ? store.t("enabled") : store.t("disabled")).font(.caption)
                    VStack(alignment: .leading, spacing: 12) {
                        Button(store.t("refresh")) { Task { message = await store.checkAndSave(source) } }
                            .accessibilityIdentifier("refresh-source")
                        Button(store.t("edit")) { editing = source }
                            .accessibilityIdentifier("edit-source")
                        Button(source.enabled ? store.t("turnOff") : store.t("turnOn")) { store.setEnabled(source, !source.enabled) }
                            .accessibilityIdentifier("toggle-source")
                        Button(store.t("delete"), role: .destructive) { store.deleteSource(source) }.disabled(store.loading)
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
        .sheet(item: $editing, onDismiss: { store.clearVerification() }) { source in
            SourceEditor(source: source) { store.clearVerification(); editing = nil }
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
    private var addressFields: SourceRecord {
        var value = source
        value.excludedGroups = nil
        value.skipAdult = nil
        return value
    }

    private func sourceType(_ kind: String, _ detail: String, _ icon: String, _ color: Color) -> some View {
        Button {
            source.kind = kind
            choosing = false
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(.white).font(.title2)
                    .frame(width: 52,height: 52).background(color.gradient, in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading) {
                    Text(store.t(kind)).font(.headline)
                    Text(store.t(detail)).font(.subheadline).foregroundStyle(store.palette.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }.padding(14).glass(24)
        }
        .foregroundStyle(store.palette.text)
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
        .accessibilityIdentifier("choose-" + kind)
    }

    @State private var choosing = false
    @State private var importing = false

    var body: some View {
        NavigationStack {
            Form {
                if choosing {
                    sourceType("m3u", "byFile", "plus.square.fill", .blue)
                    sourceType("xtream", "byServer", "lock.fill", .indigo)
                    sourceType("stalker", "byPortal", "tv", .pink)
                } else {
                TextField(store.t("name"), text: $source.name).accessibilityIdentifier("source-name")
                Picker(store.t("sources"), selection: $source.kind) {
                    Text(store.t("m3u")).tag("m3u")
                    Text(store.t("xtream")).tag("xtream")
                    Text(store.t("stalker")).tag("stalker")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("source-kind")
                TextField(source.kind == "m3u" ? store.t("url") : source.kind == "xtream" ? store.t("server") : store.t("portal"), text: $source.url)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled().keyboardType(.URL)
                    .accessibilityIdentifier("source-url")
                if source.kind != "m3u" {
                    TextField(store.t("login"), text: $source.login).accessibilityIdentifier("source-login")
                    SecureField(store.t("password"), text: $source.password)
                }
                if source.kind == "stalker" {
                    TextField(store.t("mac"), text: $source.mac).accessibilityIdentifier("source-mac")
                    Button(store.t("generate")) { source.mac = randomMac() }.accessibilityIdentifier("generate-mac")
                    TextField(store.t("model"), text: $source.model)
                    TextField(store.t("serial"), text: $source.serial)
                }
                if source.kind == "m3u" {
                    Button(store.t("file")) { importing = true }.accessibilityIdentifier("source-file")
                }
                TextField("XMLTV", text: Binding(get: { source.epgUrls.joined(separator: ",") }, set: { source.epgUrls = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } })).textInputAutocapitalization(.never).accessibilityIdentifier("source-epg")
                Toggle(store.t("enabled"), isOn: $source.enabled)
                Toggle(store.t("sourceAuto"), isOn: $source.refreshOnLaunch)
                Toggle(store.t("skipAdult"), isOn: Binding(get: { source.skipAdult == true }, set: { source.skipAdult = $0 }))
                if !store.checkedGroups.isEmpty {
                    NavigationLink(store.t("sourceGroups")) { GroupSelection(source: $source) }
                        .accessibilityIdentifier("source-groups")
                }
                if store.loading { ProgressView() }
                Button(store.t("check")) {
                    if source.kind == "stalker" && source.mac.isEmpty { source.mac = randomMac() }
                    status = nil
                    Task {
                        let candidate = source
                        let result = await store.checkAndSave(candidate, checkOnly: true)
                        if candidate == source { status = result ?? "OK" }
                    }
                }
                .disabled(store.loading || !store.catalogReady)
                .accessibilityIdentifier("source-check")
                Button(store.t("save")) {
                    Task {
                        let err = await store.checkAndSave(source)
                        status = err
                        if err == nil { onClose() }
                    }
                }
                .disabled(store.loading)
                .accessibilityIdentifier("source-save")
                }
            }
            .scrollContentBackground(.hidden)
            .background(CanvasBackground())
            .onAppear { choosing = source.url.isEmpty && source.name.isEmpty }
            .navigationTitle(store.t(choosing ? "chooseSource" : "sources")).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                if let status {
                    Text(status).foregroundStyle(status == "OK" ? Color.green : Color.red)
                        .padding(8).frame(maxWidth: .infinity).background(.regularMaterial)
                        .accessibilityIdentifier(status == "OK" ? "source-verified" : "source-error")
                }
            }
            .onChange(of: addressFields) { _ in status = nil; store.clearVerification() }

            .scrollDismissesKeyboard(.immediately)
            .toolbar { Button(store.t("cancel"), action: onClose).accessibilityIdentifier("source-cancel") }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                if case .success(let url) = result {
                    Task {
                        do {
                            let path = try await Task.detached {
                                let accessed = url.startAccessingSecurityScopedResource()
                                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                                let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                                    .appendingPathComponent("imports", isDirectory: true)
                                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                                let copy = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(url.pathExtension)
                                try FileManager.default.copyItem(at: url, to: copy)
                                return copy.path
                            }.value
                            source.url = path
                            if source.name.isEmpty { source.name = url.lastPathComponent }
                        } catch { status = store.t("fileError") }
                    }
                }
            }
        }
    }

    private func randomMac() -> String {
        PinHash.randomMac()
    }
}

private struct GroupSelection: View {
    @EnvironmentObject var store: AppStore
    @Binding var source: SourceRecord
    @State private var query = ""
    var body: some View {
        List(store.checkedGroups.filter { $0.matchesQuery(query) }, id: \.self) { name in
            Toggle(name, isOn: Binding(get: {
                !(source.excludedGroups ?? []).contains(name)
            }, set: { enabled in
                var excluded = Set(source.excludedGroups ?? [])
                if enabled { excluded.remove(name) } else { excluded.insert(name) }
                source.excludedGroups = excluded.sorted()
            }))
        }.searchable(text: $query).navigationTitle(store.t("sourceGroups"))
    }
}
