// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let visible = store.visibleChannels()
        let byGroup = store.index.groups
        let byID = store.index.byID
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if visible.isEmpty { header }
                if visible.isEmpty { QuickSections() }
                if store.loading || !store.catalogReady { ProgressView() }
                if store.catalogReady && visible.isEmpty && store.visibleMovies().isEmpty {
                    Text(store.t("needSource")).foregroundStyle(store.palette.secondary).padding()
                    NavigationLink(store.t("sources")) { SourcesView() }
                        .accessibilityIdentifier("home-sources")
                    Button(store.t("demo")) { Task { await store.loadDemo() } }
                        .accessibilityIdentifier("load-demo")
                } else {
                    if !visible.isEmpty {
                        HomeHero(channels: Array(visible.prefix(5)))
                            .padding(.horizontal,-16).padding(.top,-16)
                            .overlay(alignment: .top) { header }
                    }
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
                    if !visible.isEmpty { QuickSections() }
                    ForEach([false,true], id: \.self) { shows in
                        let titles = Array((shows ? store.index.shows : store.index.films).prefix(16))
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
                    ForEach(store.index.names, id: \.self) { group in
                        Text(store.groupName(group)).font(.headline).foregroundStyle(store.palette.text)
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
    @State private var queuedChannel: ChannelItem?
    @Environment(\.verticalSizeClass) private var heightClass

    @State private var results: [ChannelItem] = []
    private var filtered: [ChannelItem] {
        group.isEmpty && query.isEmpty && sort == "default" ? store.index.channels : results
    }
    @State private var choices: String?

    private func option(_ title: String, _ key: String, sorting: Bool = false) -> some View {
        let active = sorting ? sort == key : group == key
        return Button {
            if sorting { sort = key } else { group = key }
            choices = nil
        } label: {
            Text(title).font(.subheadline.bold()).padding(.horizontal, 14).frame(height: 44)
                .background { if active { Capsule().fill(spectrum) } }.glass(22)
        }
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(sorting ? "sort-" + key : (key.isEmpty ? "category-all" : "category-option"))
    }

    private var choiceStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                if choices == "sort" {
                    option(store.t("standard"), "default", sorting: true)
                    option(store.t("byName"), "name", sorting: true)
                } else {
                    option(store.t("all"), "")
                    option(store.t("favorites"), "__fav")
                    option(store.t("recent"), "__recent")
                    if store.shell != "vizo" || groups {
                        ForEach(store.index.names, id: \.self) { name in option(store.groupName(name), name) }
                    }
                }
            }.padding(.horizontal)
        }.frame(height: 48).foregroundStyle(store.palette.text)
    }

    @ViewBuilder private var controls: some View {
            HStack(spacing: 8) {
                Button { choices = choices == "category" ? nil : "category" } label: {
                    Text(category + " · " + String(filtered.count)).font(.subheadline.bold()).lineLimit(1)
                        .padding(.horizontal,15).frame(height: 44).foregroundStyle(.white).background(spectrum, in: Capsule())
                }.accessibilityIdentifier("live-category")
                Button { choices = choices == "sort" ? nil : "sort" } label: {
                    Text(store.t(sort == "name" ? "byName" : "sort")).font(.caption.bold()).padding(.horizontal,12).frame(height: 44).glass(22)
                }.accessibilityIdentifier("live-sort")
                if let channel = filtered.first {
                    Button { schedule = channel } label: { Image(systemName: "calendar").frame(width: 44,height: 44).glass(22) }
                        .accessibilityIdentifier("live-schedule").accessibilityLabel(store.t("program"))
                }
                Spacer(minLength: 0)
            }.foregroundStyle(store.palette.text).padding(.horizontal)
            if choices != nil { choiceStrip }
            TextField(store.t("search"), text: $query).padding(13).glass(15)
                .padding(.horizontal).accessibilityIdentifier("live-search")
    }

    var body: some View {
        VStack(alignment: .leading) {
            if store.mode != "lite" { SectionHeader(name: "live").padding(.horizontal) }
            controls
            if let current = preview.flatMap({ store.index.byID[$0.id] }) ?? filtered.first, store.mode != "lite", !store.showSettings, heightClass != .compact, store.canPreview(current) {
                OnAirPreview(channel: current).padding(.horizontal, 12)
                    .onChange(of: store.playing) { if $0 == nil { store.startPreview(current) } }
            }
            if store.mode != "lite" && (store.shell == "vizo" ? !rows : tiles) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: store.shell == "vizo" ? 164 : 118))]) {
                        ForEach(filtered) { ch in
                            channelTile(ch)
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
                            Text(String(store.index.numbers[ch.id] ?? 0)).font(.caption2).foregroundStyle(store.palette.secondary)
                            Text(ch.name).font(.headline).foregroundStyle(store.palette.text)
                            ProgrammeSummary(channel: ch)
                        }
                        Spacer()
                        if ch.favorite { Image(systemName: "star.fill").foregroundStyle(store.palette.accent) }
                        if ch.catchup { Text(store.t("archive")).font(.caption).foregroundStyle(store.palette.live) }
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground((preview?.id ?? filtered.first?.id) == ch.id ? store.palette.accent.opacity(0.13) : Color.clear)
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
        .task(id: [store.index.identity.uuidString, group, query, sort, group == "__recent" ? store.recent.first ?? "" : ""]) {
            await searchChannels()
        }
        .fullScreenCover(item: $schedule, onDismiss: {
            if let queuedChannel { self.queuedChannel = nil; store.openChannel(queuedChannel) }
        }) { ch in
            NavigationStack { StationSchedule(channel: ch, playPreview: { queuedChannel = ch; schedule = nil }) }
        }
        .background(CanvasBackground())
    }

    private func channelTile(_ ch: ChannelItem) -> some View {
        ZStack(alignment: .topTrailing) {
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
            if ch.catchup {
                Button { schedule = ch } label: {
                    Image(systemName: "clock.arrow.circlepath").frame(width: 44,height: 44).glass(22)
                }.accessibilityLabel(store.t("archive")).accessibilityIdentifier("tile-archive-" + ch.id)
                    .padding(6)
            }
        }
        .contextMenu {
            Button(store.t("favorites")) { store.toggleFavorite(ch) }
            Button(store.t("program")) { schedule = ch }
        }
    }

    private var category: String {
        switch group {
        case "": return store.t("all")
        case "__fav": return store.t("favorites")
        case "__recent": return store.t("recent")
        default: return store.groupName(group)
        }
    }

    private func searchChannels() async {
        results = []
        preview = nil
        let key = group, needle = query, order = sort
        guard !key.isEmpty || !needle.isEmpty || order != "default" else { return }
        if !needle.isEmpty { try? await Task.sleep(nanoseconds: 160_000_000) }
        guard !Task.isCancelled else { return }
        let index = store.index
        let recent = store.recent
        let matches = await Task.detached {
            var list = index.channels
            if key == "__fav" { list = list.filter(\.favorite) }
            else if key == "__recent" { list = recent.compactMap { index.byID[$0] } }
            else if !key.isEmpty { list = index.groups[key] ?? [] }
            if !needle.isEmpty { list = list.filter { $0.name.matchesQuery(needle) } }
            if order == "name" { list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
            return list
        }.value
        if !Task.isCancelled { results = matches }
    }

}

struct GuideView: View {
    @EnvironmentObject var store: AppStore
    @State private var anchor = Date()
    @State private var query = ""
    @State private var archive = false
    @State private var schedule: ChannelItem?
    @State private var filter = "all"
    @State private var matches = [ChannelItem]()
    @State private var now = Date().timeIntervalSince1970
    private func guideSummary(_ channel: ChannelItem) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            VStack(alignment: .leading, spacing: 4) {
                if let event = store.currentProgramme(channel.id) {
                    HStack(spacing: 4) {
                        Text(store.t("nowPlaying"))
                        Text(Date(timeIntervalSince1970: event.start), style: .time)
                        Text("–")
                        Text(Date(timeIntervalSince1970: event.stop), style: .time)
                    }.foregroundStyle(.cyan).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    Text(channel.name + " · " + event.title).font(.subheadline.bold()).lineLimit(2)
                } else { Text(channel.name).font(.subheadline.bold()) }
            }
        }
    }

    private let hour: CGFloat = 155

    var body: some View {
        let start = floor(anchor.timeIntervalSince1970 / 3600) * 3600
        let channels = (query.isEmpty && !archive && filter == "all") ? store.index.channels : matches
        let currentDate = Date(timeIntervalSince1970: start)
        VStack(spacing: 10) {
            if store.mode != "lite" { SectionHeader(name: "guide") }
            HStack {
                if let current = channels.first {
                    StationIcon(channel: current)
                    guideSummary(current)
                }
                Spacer()
                Button(store.t("archive")) {
                    archive.toggle()
                    anchor = Date().addingTimeInterval(archive ? -10800 : 0)
                }.accessibilityIdentifier("guide-archive")
            }
            TextField(store.t("search"), text: $query).padding(12).glass(15).accessibilityIdentifier("guide-search")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(["favorites","recent","all"], id: \.self) { key in
                        Button(store.t(key)) { filter = key }.font(.subheadline.bold()).padding(.horizontal,14).frame(height: 42).background { if key == filter { Capsule().fill(spectrum) } }.glass(22).accessibilityIdentifier("filter-" + key)
                    }
                    DatePicker("", selection: $anchor, displayedComponents: .date).labelsHidden().accessibilityLabel(store.t("guide"))
                }
            }
            HStack {
                Button(store.t("earlierSlot")) { anchor.addTimeInterval(-10800) }.accessibilityIdentifier("guide-prev")
                Button(store.t("liveNow")) { anchor = Date(); archive = false }.accessibilityIdentifier("guide-now")
                Button(store.t("laterSlot")) { anchor.addTimeInterval(10800) }.accessibilityIdentifier("guide-next")
                Spacer(minLength: 2)
                Text(currentDate.formatted(.dateTime.day().month(.abbreviated))).font(.caption)
            }.buttonStyle(GlassChip())
            if channels.isEmpty { Text(store.t("empty")) }
            guideGrid(channels, start: start)
        }
        .padding(.horizontal, 12)
        .foregroundStyle(store.palette.text)
        .background(CanvasBackground())
        .task(id: [store.index.identity.uuidString, store.guideRevision.uuidString, query, filter, String(archive)]) { await searchGuide() }
        .task {
            while !Task.isCancelled {
                now = Date().timeIntervalSince1970
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
        .sheet(item: $schedule) { ch in NavigationStack { StationSchedule(channel: ch) } }
    }

    @ViewBuilder private func timeMarker(_ start: Double) -> some View {
        if now >= start && now < start + 21600 {
            Text(Date(timeIntervalSince1970: now), style: .time)
                .font(.caption2.bold().monospacedDigit())
                .foregroundStyle(.black)
                .frame(width: 76, height: 22)
                .background(Color.cyan, in: Capsule())
                .offset(x: 94 + CGFloat((now - start) / 3600) * hour - 38)
                .allowsHitTesting(false)
        }
    }

    private func guideGrid(_ channels: [ChannelItem], start: Double) -> some View {
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        ForEach(0..<6, id: \.self) { i in
                            let mark = start + Double(i) * 3600
                            Text(Date(timeIntervalSince1970: mark), style: .time)
                                .font(.caption.monospacedDigit()).frame(width: hour, alignment: .leading)
                                .opacity(now >= start && now < start + 21600 && now > mark - 960 && now < mark + 2160 ? 0 : 1)
                        }
                    }.padding(.leading, 94)
                    .frame(height: 26)
                    .overlay(alignment: .leading) { timeMarker(start) }
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(channels) { ch in
                                HStack(spacing: 0) {
                                    Button { schedule = ch } label: {
                                        HStack(spacing: 5) {
                                            StationIcon(channel: ch)
                                            Text(ch.name).font(.caption2.bold()).lineLimit(3)
                                        }.frame(width: 94,alignment: .leading)
                                    }
                                    timeline(ch, start, now)
                                }
                            }
                        }
                    }
                }
            }
    }

    private func searchGuide() async {
        matches = []
        guard archive || !query.isEmpty || filter != "all" else { return }
        if !query.isEmpty { try? await Task.sleep(nanoseconds: 150_000_000) }
        guard !Task.isCancelled else { return }
        let recent = Set(store.recent)
        let channels = store.index.channels
        let events = store.guideIndex
        let mode = filter, needle = query
        let past = archive
        let result = await Task.detached {
            channels.filter { ch in
                if past && !ch.catchup { return false }
                if mode == "favorites" && !ch.favorite { return false }
                if mode == "recent" && !recent.contains(ch.id) { return false }
                return ch.name.matchesQuery(needle) || events[ch.id]?.contains { $0.title.matchesQuery(needle) } == true
            }
        }.value
        if !Task.isCancelled { matches = result }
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
                        HStack(spacing: 2) {
                            Text(Date(timeIntervalSince1970: item.start), style: .time)
                            Text("–")
                            Text(Date(timeIntervalSince1970: item.stop), style: .time)
                        }.font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(5)
                    .frame(width: max(1, width - 2), height: 66, alignment: .leading)
                    .background(item.start <= now && !past ? store.palette.accent.opacity(0.22) : store.palette.card.opacity(0.67))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(past && !ch.catchup)
                .accessibilityIdentifier("guide-" + item.id)
                .offset(x: CGFloat((left - start) / 3600) * hour)
            }
            if now >= start && now < end {
                Rectangle().fill(Color.cyan).frame(width: 2, height: 68)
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

    private func categoryButton(_ title: String, _ key: String) -> some View {
        Button { group = key } label: {
            Text(title).font(.subheadline.bold()).padding(.horizontal, 14)
                .frame(minHeight: 44).foregroundStyle(store.palette.text)
                .background { if group == key { Capsule().fill(spectrum) } }
                .glass(22)
        }
        .accessibilityAddTraits(group == key ? .isSelected : [])
    }

    @State private var matches = [MovieItem]()
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading) {
            Text(series ? store.t("series") : store.t("movies")).font(.title.bold()).foregroundStyle(store.palette.text).padding()
            let all = series ? store.index.shows : store.index.films
            TextField(store.t("search"), text: $search).padding(13).glass(15).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    categoryButton(store.t(series ? "series" : "movies"), "")
                    categoryButton(store.t("latest"), "__new")
                    ForEach(series ? store.index.seriesGroups : store.index.filmGroups, id: \.self) { category in
                        categoryButton(store.groupName(category), category)
                    }
                }.buttonStyle(.plain).padding(.horizontal)
            }
            let items = search.isEmpty && group.isEmpty ? all : matches
            if searching { ProgressView() } else if items.isEmpty {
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
        .task(id: [store.index.identity.uuidString, search, group, String(series)]) {
            guard !search.isEmpty || !group.isEmpty else { matches = []; searching = false; return }
            searching = true
            let input = series ? store.index.shows : store.index.films
            let needle = search
            let key = group
            if !needle.isEmpty { try? await Task.sleep(nanoseconds: 160_000_000) }
            guard !Task.isCancelled else { return }
            let result = await Task.detached {
                let found = input.filter { (key == "" || key == "__new" || $0.group == key) && $0.name.matchesQuery(needle) }
                return key == "__new" ? Array(found.suffix(100).reversed()) : found
            }.value
            if !Task.isCancelled { matches = result; searching = false }
        }
        .sheet(item: $opened) { item in
            SeriesDetail(item: item, series: series)
                .environmentObject(store)
        }
    }
}

private struct LibraryActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.bold())
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle()).glass(16)
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

struct SeriesDetail: View {
    @EnvironmentObject var store: AppStore
    let item: MovieItem
    @State private var marked = false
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
                Text(item.plot.isEmpty ? store.groupName(item.group) : item.plot)
                if !series {
                    Button(store.t("continue")) { launch(item) }
                        .accessibilityIdentifier("play-movie")
                    DownloadButton(movie: item)
                }
                Button {
                    store.markWatched(item)
                    marked = true
                } label: {
                    Label(store.t("watched"), systemImage: marked || item.watched ? "checkmark.circle.fill" : "circle")
                }
                .disabled(marked || item.watched)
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
            .buttonStyle(LibraryActionStyle())
            .frame(maxWidth: 620, alignment: .leading)
            .padding()
        }
        .foregroundStyle(store.palette.text)
        .background(CanvasBackground())
        .task { if series { await store.loadSeries(item) } }
    }
}

struct SearchView: View {
    @State private var hits = ([ChannelItem](), [MovieItem]())
    @State private var searching = false
    @EnvironmentObject var store: AppStore
    @State private var query = ""

    var body: some View {
        VStack {
            TextField(store.t("search"), text: $query)
                .padding(14).glass(18).padding()
                .accessibilityIdentifier("global-search")
            List {
                if searching { ProgressView() }
                ForEach(query.isEmpty ? store.index.channels : hits.0) { ch in
                    Button { store.openChannel(ch) } label: {
                        HStack { StationIcon(channel: ch); Text(ch.name).bold() }
                    }.foregroundStyle(store.palette.text)
                }.listRowBackground(Color.clear)
                ForEach(query.isEmpty ? store.index.videos : hits.1) { m in
                    NavigationLink(m.name) { SeriesDetail(item: m, series: m.series) }
                }.listRowBackground(Color.clear)
            }.scrollContentBackground(.hidden)
        }
        .navigationTitle(store.t("search"))
        .background(CanvasBackground())
        .task(id: [store.index.identity.uuidString, query]) {
            hits = ([], [])
            searching = !query.isEmpty
            guard searching else { return }
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            let needle = query, index = store.index
            let result = await Task.detached {
                (index.channels.filter { $0.name.matchesQuery(needle) },
                 index.videos.filter { $0.name.matchesQuery(needle) })
            }.value
            if !Task.isCancelled { hits = result; searching = false }
        }
    }
}

struct SourcesView: View {
    @EnvironmentObject var store: AppStore
    @State private var editing: SourceRecord?
    @State private var message: String?

    var body: some View {
        List {
            if let first = store.guideOffers.first, let source = store.sourcesForCurrent().first(where: { $0.id == first }) {
                Section(store.t("guideOffers") + " · " + String(store.guideOffers.count)) {
                    Text(source.name).bold()
                    Text(store.t("offerBody")).font(.footnote)
                    Button(store.t("guideOffers")) { editing = source }
                    Button(store.t("guideOfferLater")) { store.skipOffer(source) }
                }
            }
            if store.currentProfile?.guest == true { Text(store.t("guestCapacity")).font(.footnote) }
            ForEach(store.sourcesForCurrent()) { source in
                VStack(alignment: .leading) {
                    HStack {
                        Text(source.name).font(.headline).lineLimit(2)
                        Spacer()
                        Text(store.t(source.kind)).font(.caption)
                        Text(source.enabled ? store.t("enabled") : store.t("disabled")).font(.caption.bold())
                            .padding(6).background((source.enabled ? Color.mint : Color.secondary).opacity(0.18), in: Capsule())
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Button(store.t("refresh")) { Task { message = await store.checkAndSave(source) } }
                            .buttonStyle(GlassChip()).accessibilityIdentifier("refresh-source")
                        Spacer(minLength: 0)
                        Button { editing = source } label: { Image(systemName: "pencil").frame(width: 40,height: 40).glass(22) }.accessibilityLabel(store.t("edit"))
                            .accessibilityIdentifier("edit-source")
                        Button { store.setEnabled(source, !source.enabled) } label: { Image(systemName: "power").frame(width: 40,height: 40).glass(22) }.accessibilityLabel(source.enabled ? store.t("turnOff") : store.t("turnOn"))
                            .accessibilityIdentifier("toggle-source")
                        Button(role: .destructive) { store.deleteSource(source) } label: { Image(systemName: "trash").frame(width: 40,height: 40).glass(22) }.accessibilityLabel(store.t("delete")).disabled(store.loading)
                            .accessibilityIdentifier("delete-source")
                    }
                }
            }
            .buttonStyle(.borderless)
            .listRowBackground(GlassSurface(radius: 18).padding(.vertical,3)).listRowSeparator(.hidden)
            Button(store.t("add")) {
                editing = SourceRecord(id: UUID().uuidString, profileId: store.currentProfile?.id ?? "guest", name: "", kind: "m3u", url: "", login: "", password: "", mac: "", serial: "", model: "MAG250", enabled: true, refreshOnLaunch: true, epgUrls: [])
            }
            .accessibilityIdentifier("add-source").font(.headline).foregroundStyle(.white)
            .listRowBackground(spectrum.clipShape(Capsule())).listRowSeparator(.hidden)
        }
        .scrollContentBackground(.hidden).background(CanvasBackground())
        .navigationTitle(store.t("sources")).navigationBarTitleDisplayMode(.large)
        .fullScreenCover(item: $editing, onDismiss: { store.clearVerification() }) { source in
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
    private func value(_ key: WritableKeyPath<SourceRecord,String?>, fallback: String = "") -> Binding<String> {
        Binding(get: { source[keyPath: key] ?? fallback }, set: { source[keyPath: key] = $0 })
    }

    @ViewBuilder private var macActions: some View {
        Button { source.mac = randomMac() } label: {
            Label(store.t("generate"), systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline.bold()).foregroundStyle(.white)
                .padding(.horizontal, 15).frame(minHeight: 44).background(spectrum, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("generate-mac")
        Button {
            UIPasteboard.general.setItems([[UTType.plainText.identifier: source.mac]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
            copied = true
        } label: {
            Label(store.t(copied ? "copiedAddress" : "copyAddress"), systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(.subheadline.bold()).foregroundStyle(store.palette.text)
                .padding(.horizontal, 15).frame(minHeight: 44).glass(22)
        }.buttonStyle(.plain).disabled(source.mac.isEmpty).accessibilityIdentifier("copy-mac")
    }

    @ViewBuilder private var providerFields: some View {
                if source.kind == "stalker" {
                    TextField(store.t("mac"), text: $source.mac).autocorrectionDisabled().privacySensitive().accessibilityIdentifier("source-mac")
                    Text(store.t("macHint")).font(.footnote).foregroundStyle(store.palette.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { macActions }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 10) { macActions }
                    }
                    .listRowBackground(Color.clear)
                    .onChange(of: source.mac) { _ in copied = false }
                }
                if source.kind != "m3u" {
                    TextField(store.t("login"), text: $source.login).textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive().accessibilityIdentifier("source-login")
                    SecureField(store.t("password"), text: $source.password)
                }
                if source.kind == "stalker" {
                    Section(store.t("deviceInfo")) {
                        TextField(store.t("model"), text: $source.model)
                        TextField(store.t("serial"), text: $source.serial)
                        TextField(store.t("deviceId"), text: value(\.deviceId))
                        TextField(store.t("deviceId") + " 2", text: value(\.deviceId2))
                        SecureField(store.t("portalSignature"), text: value(\.signature))
                        Picker(store.t("serverZone"), selection: value(\.timezone)) {
                            Text(store.t("auto")).tag("")
                            ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { zone in Text(zone).tag(zone) }
                        }
                    }.autocorrectionDisabled().textInputAutocapitalization(.never).privacySensitive()
                }
                if source.kind == "xtream" {
                    Picker(store.t("streamFormat"), selection: value(\.liveFormat, fallback: "ts")) {
                        Text("MPEG-TS").tag("ts")
                        Text("HLS").tag("m3u8")
                    }
                }
    }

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

    @State private var copied = false
    @State private var choosing = false
    @State private var importing = false

    @FocusState private var urlFocused: Bool

    private var sourceActions: some View {
        VStack(spacing: 10) {
            if !store.checkedGroups.isEmpty {
                NavigationLink(store.t("sourceGroups")) { GroupSelection(source: $source) }
                    .accessibilityIdentifier("source-groups")
            }
            if store.loading { ProgressView() }
            HStack(spacing: 12) {
                Button(store.t("check")) {
                    urlFocused = false
                    if source.kind == "stalker" && source.mac.isEmpty { source.mac = randomMac() }
                    status = nil
                    Task {
                        let candidate = source
                        let result = await store.checkAndSave(candidate, checkOnly: true)
                        if candidate == source { status = result ?? "OK" }
                    }
                }
                .buttonStyle(GlassChip())
                .disabled(store.loading || !store.catalogReady)
                .accessibilityIdentifier("source-check")
                Button(store.t("save")) {
                    urlFocused = false
                    Task {
                        let err = await store.checkAndSave(source)
                        status = err
                        if err == nil { onClose() }
                    }
                }
                .disabled(store.loading)
                .font(.headline).foregroundStyle(.white).padding(.horizontal,22).frame(minHeight: 44).background(spectrum,in: Capsule())
                .accessibilityIdentifier("source-save")
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    var body: some View {
        NavigationStack {
            Form {
                if choosing {
                    sourceType("m3u", "byFile", "plus.square.fill", .blue)
                    sourceType("xtream", "byServer", "lock.fill", .indigo)
                    sourceType("stalker", "byPortal", "tv", .pink)
                } else {
                Group {
                Picker(store.t("sources"), selection: $source.kind) {
                    Text(store.t("m3u")).tag("m3u")
                    Text(store.t("xtream")).tag("xtream")
                    Text(store.t("stalker")).tag("stalker")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("source-kind")
                TextField(store.t("name"), text: $source.name).accessibilityIdentifier("source-name")
                TextField(source.kind == "m3u" ? store.t("url") : source.kind == "xtream" ? store.t("server") : store.t("portal"), text: $source.url)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled().keyboardType(.URL)
                    .focused($urlFocused).privacySensitive().accessibilityIdentifier("source-url")
                providerFields
                if source.kind == "m3u" {
                    Button(store.t("file")) { importing = true }.accessibilityIdentifier("source-file")
                }
                TextField("XMLTV", text: Binding(get: { source.epgUrls.joined(separator: ",") }, set: { source.epgUrls = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } })).textInputAutocapitalization(.never).accessibilityIdentifier("source-epg")
                Toggle(store.t("enabled"), isOn: $source.enabled)
                Toggle(store.t("sourceAuto"), isOn: $source.refreshOnLaunch)
                Toggle(store.t("skipAdult"), isOn: Binding(get: { source.skipAdult == true }, set: { source.skipAdult = $0 }))

                }
                .listRowBackground(GlassSurface(radius: 16).padding(.vertical, 3))
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 12,leading: 15,bottom: 12,trailing: 15))
                }
            }
            .scrollContentBackground(.hidden)
            .background(CanvasBackground())
            .safeAreaInset(edge: .bottom) { if !choosing { sourceActions } }
            .onAppear { choosing = source.url.isEmpty && source.name.isEmpty }
            .navigationTitle(store.t(choosing ? "chooseSource" : source.kind)).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                if let status {
                    Text(status).foregroundStyle(status == "OK" ? Color.green : Color.red)
                        .padding(8).frame(maxWidth: .infinity).background(.regularMaterial)
                        .accessibilityIdentifier(status == "OK" ? "source-verified" : "source-error")
                }
            }
            .onChange(of: addressFields) { _ in status = nil; store.clearVerification() }

            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: onClose) { Image(systemName: "arrow.left").frame(width: 40,height: 40).glass(22) }
                        .accessibilityLabel(store.t("cancel")).accessibilityIdentifier("source-cancel")
                }
            }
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
            Toggle(store.groupName(name), isOn: Binding(get: {
                !(source.excludedGroups ?? []).contains(name)
            }, set: { enabled in
                var excluded = Set(source.excludedGroups ?? [])
                if enabled { excluded.remove(name) } else { excluded.insert(name) }
                source.excludedGroups = excluded.sorted()
            }))
        }.searchable(text: $query).navigationTitle(store.t("sourceGroups"))
    }
}
