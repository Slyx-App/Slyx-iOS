// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import AVKit

extension String {
    func matchesQuery(_ value: String) -> Bool {
        value.isEmpty || range(of: value, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) != nil
    }
}

struct QuickSections: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                entry("favorites","heart.fill") { ChannelCollection(mode: "favorites") }
                entry("recent","clock") { ChannelCollection(mode: "recent") }
                entry("sport","figure.run") { ChannelCollection(mode: "sport") }
                entry("multi","square.grid.2x2") { MultiScreen() }
                entry("remote","appletvremote.gen1") { RemoteView() }
                entry("local","folder") { LocalFilesView() }
                entry("audio","slider.horizontal.3") { ScrollView { EqualizerPanel() }.background(CanvasBackground()).navigationTitle(store.t("audio")) }
            }
        }.accessibilityIdentifier("quick-sections")
    }

    private func entry<Destination: View>(_ key: String, _ symbol: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink(destination: destination()) {
            Label(store.t(key), systemImage: symbol).font(.caption.bold()).padding(12).glass(22)
        }.buttonStyle(.plain).accessibilityIdentifier("quick-" + key)
    }
}

struct ChannelCollection: View {
    @EnvironmentObject var store: AppStore
    let mode: String

    @State private var groups = [String: [ChannelItem]]()
    @State private var loading = true
    @State private var minute = 0

    private func reload() async {
        let index = store.index
        let recent = store.recent
        let guide = store.guideIndex
        let selection = mode
        let now = Date().timeIntervalSince1970
        let result = await Task.detached(priority: .userInitiated) { () -> [String: [ChannelItem]] in
            if selection == "recent" {
                let items = recent.compactMap { index.byID[$0] }
                return items.isEmpty ? [:] : ["": items]
            }
            var sections = [String: [ChannelItem]]()
            let sports = ["sport","спорт","football","футбол","hockey","хоккей","tennis"]
            for item in index.channels {
                if selection == "favorites" {
                    guard item.favorite else { continue }
                } else {
                    let event = guide[item.id]?.first { $0.start <= now && now < $0.stop }
                    let fields = [item.group, item.name, event?.title ?? ""].joined(separator: " ")
                    guard sports.contains(where: { fields.matchesQuery($0) }) else { continue }
                }
                sections[item.group,default: []].append(item)
            }
            return sections
        }.value
        if !Task.isCancelled { groups = result; loading = false }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading) {
                if loading { ProgressView() }
                else if groups.isEmpty { Text(store.t("empty")).padding() }
                ForEach(groups.keys.sorted(), id: \.self) { name in
                    if !name.isEmpty { Text(store.groupName(name)).font(.headline) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))]) {
                        ForEach(groups[name] ?? []) { ch in
                            Button { store.openChannel(ch) } label: {
                                VStack(alignment: .leading) {
                                    StationIcon(channel: ch)
                                    Text(ch.name).bold().lineLimit(2)
                                    ProgrammeSummary(channel: ch)
                                }.padding(12).frame(maxWidth: .infinity, minHeight: 125, alignment: .leading).glass()
                            }.buttonStyle(.plain).accessibilityIdentifier("collection-" + ch.id)
                        }
                    }
                }
            }.padding()
        }.navigationTitle(store.t(mode)).background(CanvasBackground())
        .task(id: [mode, store.index.identity.uuidString, store.guideRevision.uuidString, String(minute)] + store.recent) {
            await reload()
        }
        .task(id: mode) {
            guard mode == "sport" else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                minute += 1
            }
        }
    }
}

struct MultiScreen: View {
    @EnvironmentObject var store: AppStore
    @State private var selected: [ChannelItem] = []
    @State private var audible: String?
    @State private var sources = [ChannelItem]()
    var body: some View {
        VStack {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: selected.count < 2 ? 1 : 2)) {
                ForEach(selected) { item in
                    VideoTile(item: item, audible: audible == item.id)
                        .onTapGesture { audible = item.id }
                        .accessibilityLabel(item.name)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { audible = item.id }
                }
            }
            if sources.isEmpty { Text(store.t("multiHint")).padding() }
            List(sources) { ch in
                let active = selected.contains { $0.id == ch.id }
                Button {
                    if active {
                        selected.removeAll { $0.id == ch.id }
                        if audible == ch.id { audible = selected.first?.id }
                    } else if selected.count < 4 {
                        selected.append(ch)
                        if audible == nil { audible = ch.id }
                    }
                } label: {
                    Label(ch.name, systemImage: active ? "checkmark.circle.fill" : "plus.circle")
                }.disabled(!active && selected.count >= 4)
            }.scrollContentBackground(.hidden)
        }.navigationTitle(store.t("multi")).background(CanvasBackground())
        .task(id: [store.index.identity.uuidString] + store.lockedGroups) {
            let index = store.index
            let blocked = Set(store.lockedGroups)
            selected.removeAll { item in
                guard let updated = index.byID[item.id] else { return true }
                return updated.locked || blocked.contains(updated.group) || updated.url != item.url
            }
            if !selected.contains(where: { $0.id == audible }) { audible = selected.first?.id }
            let filtered = await Task.detached {
                index.channels.filter { !$0.locked && !blocked.contains($0.group) && $0.url.lowercased().contains(".m3u8") }
            }.value
            if !Task.isCancelled { sources = filtered }
        }
    }
}

private struct VideoTile: View {
    let item: ChannelItem
    let audible: Bool
    @State private var player = AVPlayer()
    var body: some View {
        PlayerLayerSurface(player: player, fill: false) { _ in }
            .aspectRatio(16/9, contentMode: .fit)
            .overlay(alignment: .bottomLeading) {
                Label(item.name, systemImage: audible ? "speaker.wave.2" : "speaker.slash")
                    .font(.caption).foregroundStyle(.white).padding(5).background(.black.opacity(0.6))
            }
            .onAppear {
                if let url = URL(string: item.url) {
                    player.replaceCurrentItem(with: AVPlayerItem(url: url))
                    player.isMuted = !audible
                    player.play()
                }
            }
            .onChange(of: audible) { player.isMuted = !$0 }
            .onDisappear { player.pause(); player.replaceCurrentItem(with: nil) }
    }
}
