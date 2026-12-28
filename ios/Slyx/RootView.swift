// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var unlockPin = ""

    private var playback: Binding<PlaybackItem?> {
        Binding(
            get: {
                if let channel = store.playing {
                    let url = store.catchupURL ?? channel.url
                    let title = store.catchupTitle ?? channel.name
                    return PlaybackItem(id: "live-" + channel.id + url, title: title, url: url, live: store.catchupURL == nil)
                }
                if let movie = store.playingMovie {
                    return PlaybackItem(id: "vod-" + movie.id, title: movie.name, url: movie.url, live: false)
                }
                return nil
            },
            set: { item in
                if item == nil {
                    store.playing = nil
                    store.playingMovie = nil
                    store.catchupURL = nil
                    store.catchupTitle = nil
                }
            }
        )
    }

    var body: some View {
        Group {
            if store.currentProfile == nil {
                WhoView()
            } else if sizeClass == .regular {
                PadShell()
            } else {
                PhoneShell()
            }
        }
        .background(store.palette.bg.ignoresSafeArea())
        .fullScreenCover(item: playback) { item in
            PlayerView(title: item.title, url: item.url, isLive: item.live)
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showSettings) {
            SettingsView().environmentObject(store)
        }
        .alert(store.t("pin"), isPresented: Binding(get: { store.pendingLocked != nil }, set: { if !$0 { store.pendingLocked = nil } })) {
            SecureField(store.t("pin"), text: $unlockPin)
            Button(store.t("check")) {
                if let channel = store.pendingLocked, store.parentalMatches(unlockPin) {
                    store.remember(channel)
                    store.playing = channel
                }
                unlockPin = ""
                store.pendingLocked = nil
            }
            Button(store.t("cancel"), role: .cancel) {
                unlockPin = ""
                store.pendingLocked = nil
            }
        }
    }
}

struct PlaybackItem: Identifiable {
    var id: String
    var title: String
    var url: String
    var live: Bool
}

struct WhoView: View {
    @EnvironmentObject var store: AppStore
    @State private var pinProfile: Profile?
    @State private var pin = ""
    @State private var newName = ""
    @State private var newPin = ""

    var body: some View {
        VStack(spacing: 24) {
            Text("SlyX").font(.system(size: 42, weight: .bold)).foregroundStyle(store.palette.accent)
            Text("PLAYER").font(.caption.weight(.semibold)).tracking(4).foregroundStyle(store.palette.secondary)
            Text(store.t("who")).font(.title.bold()).foregroundStyle(store.palette.text)
            Text("Выберите профиль и начинайте смотреть").foregroundStyle(store.palette.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(store.profiles) { profile in
                        Button {
                            if let need = profile.pin, !need.isEmpty { pinProfile = profile; pin = "" }
                            else { store.select(profile) }
                        } label: {
                            VStack {
                                Circle().fill(store.palette.accent).frame(width: 72, height: 72)
                                    .overlay(Text(String(profile.name.prefix(1))).font(.title).foregroundStyle(.white))
                                Text(profile.name).foregroundStyle(store.palette.text)
                            }
                        }
                        .accessibilityIdentifier("profile-\(profile.id)")
                    }
                }
                .padding(.horizontal)
            }
            HStack {
                TextField(store.t("name"), text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("new-profile-name")
                SecureField(store.t("pin"), text: $newPin)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("new-profile-pin")
                Button(store.t("add")) {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    store.addProfile(name: name, pin: newPin)
                    newName = ""
                    newPin = ""
                }
                .accessibilityIdentifier("add-profile")
            }
            .padding(.horizontal)
            HStack {
                Button(store.t("settings")) { store.showSettings = true }
                    .accessibilityIdentifier("open-settings")
                Picker(store.t("theme"), selection: $store.theme) {
                    Text("Неон").tag("neon")
                    Text("Глобус").tag("globus")
                    Text("Рубин").tag("ruby")
                    Text("Фиолет").tag("violet")
                    Text("Океан").tag("ocean")
                    Text("Золото").tag("gold")
                }
                .accessibilityIdentifier("theme-picker")
            }
            Spacer()
        }
        .padding(.top, 48)
        .alert(store.t("pin"), isPresented: Binding(get: { pinProfile != nil }, set: { if !$0 { pinProfile = nil } })) {
            SecureField(store.t("pin"), text: $pin)
            Button(store.t("check")) {
                if let p = pinProfile, store.pinMatches(p, pin) { store.select(p) }
                pinProfile = nil
            }
            Button(store.t("cancel"), role: .cancel) { pinProfile = nil }
        }
    }
}

struct PhoneShell: View {
    @EnvironmentObject var store: AppStore
    @State private var tab = "home"

    var body: some View {
        NavigationStack {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case "live": LiveView()
                case "guide": GuideView()
                case "movies": LibraryView(series: false)
                case "series": LibraryView(series: true)
                case "search": SearchView()
                case "local": LocalFilesView()
                default: HomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                tabButton("home", "house", store.t("home"))
                tabButton("live", "tv", store.t("live"))
                tabButton("guide", "calendar", store.t("guide"))
                tabButton("movies", "film", store.t("movies"))
                tabButton("series", "play.rectangle", store.t("series"))
                tabButton("search", "magnifyingglass", store.t("search"))
            }
            .padding(.vertical, 8)
            .background(store.palette.card)
        }
        }
    }

    private func tabButton(_ id: String, _ icon: String, _ title: String) -> some View {
        Button {
            tab = id
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(tab == id ? store.palette.accent : store.palette.secondary)
        }
        .accessibilityIdentifier("tab-\(id)")
    }
}

struct PadShell: View {
    @EnvironmentObject var store: AppStore
    @State private var section = "home"

    var body: some View {
        NavigationSplitView {
            List {
                side("home", store.t("home"))
                side("live", store.t("live"))
                side("guide", store.t("guide"))
                side("movies", store.t("movies"))
                side("series", store.t("series"))
                side("search", store.t("search"))
                side("sources", store.t("sources"))
            }
            .navigationTitle("SlyX")
        } detail: {
            switch section {
            case "live": LiveView()
            case "guide": GuideView()
            case "movies": LibraryView(series: false)
            case "series": LibraryView(series: true)
            case "search": SearchView()
            case "sources": SourcesView()
            default: HomeView()
            }
        }
    }

    private func side(_ id: String, _ title: String) -> some View {
        Button(title) { section = id }
            .accessibilityIdentifier("side-\(id)")
    }
}
