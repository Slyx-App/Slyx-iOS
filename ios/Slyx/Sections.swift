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
                entry("audio","slider.horizontal.3") { EqualizerPanel() }
            }
        }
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

    private var channels: [ChannelItem] {
        let visible = store.visibleChannels()
        if mode == "favorites" { return visible.filter(\.favorite) }
        if mode == "recent" {
            let lookup = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return store.recent.compactMap { lookup[$0] }
        }
        return visible.filter { item in
            let words = [item.group, item.name, store.currentProgramme(item.id)?.title ?? ""].joined(separator: " ")
            return ["sport","спорт","football","футбол","hockey","хоккей","tennis"].contains { words.matchesQuery($0) }
        }
    }
    var body: some View {
        let items = channels
        let groups = Dictionary(grouping: items, by: { mode == "recent" ? "" : $0.group })
        ScrollView {
            LazyVStack(alignment: .leading) {
                if items.isEmpty { Text(store.t("empty")).padding() }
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
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding()
        }.navigationTitle(store.t(mode)).background(CanvasBackground())
    }
}

struct MultiScreen: View {
    @EnvironmentObject var store: AppStore
    @State private var selected: [ChannelItem] = []
    @State private var audible: String?
    var body: some View {
        let sources = store.visibleChannels().filter { !$0.locked && !store.lockedGroups.contains($0.group) && $0.url.lowercased().contains(".m3u8") }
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
                let active = selected.contains(ch)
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
