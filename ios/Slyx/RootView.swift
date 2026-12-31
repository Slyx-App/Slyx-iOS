// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("reduceMotion") private var reduceMotion = false
    @AppStorage("largerText") private var largerText = false
    @Environment(\.dynamicTypeSize) private var systemSize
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
        .environment(\.dynamicTypeSize, largerText ? max(systemSize, .xxLarge) : systemSize)
        .onChange(of: scenePhase) { phase in if phase == .active { Task { await store.refreshIfDue() } } }
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
        .background(store.palette.bg.ignoresSafeArea())
        .fullScreenCover(item: playback) { item in
            PlayerView(title: item.title, url: item.url, isLive: item.live).id(item.id)
                .environmentObject(store)
        }
        .fullScreenCover(isPresented: $store.showSettings, onDismiss: {
            guard let item = store.pendingLocalPlayback else { return }
            store.pendingLocalPlayback = nil
            Task { await store.launchVideo(item, episode: false) }
        }) {
            SettingsView().environmentObject(store)
        }
        .alert(store.t("error"), isPresented: Binding(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) { Button("OK") { store.errorText = nil } } message: { Text(store.errorText ?? "") }
        .alert(store.t("pin"), isPresented: Binding(get: { store.pendingLocked != nil }, set: { if !$0 { store.pendingLocked = nil } })) {
            SecureField(store.t("pin"), text: $unlockPin)
            Button(store.t("check")) {
                if let channel = store.pendingLocked, store.parentalMatches(unlockPin) {
                    store.openChannel(channel, programme: store.pendingProgramme, unlocked: true)
                    store.pendingProgramme = nil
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
    @State private var adding = false
    @State private var changes = false
    @State private var remote = false
    @State private var pinProfile: Profile?
    @State private var pin = ""
    @State private var newName = ""
    @State private var newPin = ""
    private var profileFields: some View {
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
                    adding = false
                }
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("add-profile")
            }
            .padding(.horizontal)
    }

    private var profileRow: some View {
        ViewThatFits(in: .horizontal) {
            profileButtons.fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal, showsIndicators: false) { profileButtons }
        }
    }

    private var profileButtons: some View {
                HStack(spacing: 30) {
                    ForEach(store.profiles.filter { !store.hiddenProfileIDs.contains($0.id) }) { profile in
                        Button {
                            if let need = profile.pin, !need.isEmpty { pinProfile = profile; pin = "" }
                            else { store.select(profile) }
                        } label: {
                            VStack {
                                Circle().fill((profile.guest ? Color.orange : Color.teal).gradient).frame(width: 72, height: 72)
                                    .overlay { if profile.guest { Image(systemName: "bolt.fill").font(.title).foregroundStyle(.white) } else { Text(String(profile.name.prefix(1))).font(.title).foregroundStyle(.white) } }
                                Text(store.profileLabel(profile)).foregroundStyle(store.palette.text)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel(store.profileLabel(profile))
                        .accessibilityIdentifier("profile-\(profile.id)")
                    }
                    Button { store.showSettings = true } label: {
                        VStack {
                            Image(systemName: "slider.horizontal.3").font(.title).frame(width: 72,height: 72).glass(36)
                            Text(store.t("settings"))
                        }
                    }.accessibilityIdentifier("open-settings")
                .foregroundStyle(store.palette.text)
                }
                .padding(.horizontal,16).padding(.vertical,10)
    }

    private var themeTools: some View {
            HStack(spacing: 12) {
                Button { changes = true } label: { Label(store.t("change"),systemImage: "star.fill").font(.caption.bold()) }
                    .padding(.horizontal,12).frame(height: 40).glass(21)
            HStack {

                Picker(store.t("theme"), selection: $store.theme) {
                    Text(store.t("neon")).tag("neon")
                    Text(store.t("globus")).tag("globus")
                    Text(store.t("ruby")).tag("ruby")
                    Text(store.t("violet")).tag("violet")
                    Text(store.t("ocean")).tag("ocean")
                    Text(store.t("gold")).tag("gold")
                }
                .accessibilityIdentifier("theme-picker").tint(store.palette.text).glass(20)
            }
            }
    }

    var body: some View {
        GeometryReader { area in
        ScrollView {
        VStack(spacing: 18) {
            Brand()
            Text(store.t("who")).font(.largeTitle.bold()).foregroundStyle(store.palette.text)
            Text(store.t("welcome")).font(.footnote).foregroundStyle(store.palette.secondary)
            Button { remote = true } label: { Label(store.t("remote"), systemImage: "appletvremote.gen1") }.padding(.horizontal,22).padding(.vertical,12).glass(25).foregroundStyle(store.palette.text).accessibilityIdentifier("open-remote")
            profileRow
            Text(store.t("appearance")).font(.headline)
            LookSelector().padding(.horizontal, 34)
            if adding { profileFields } else {
                Button { adding = true } label: { Label(store.t("add") + " · " + store.t("profiles"),systemImage: "person.badge.plus") }
                    .font(.subheadline.bold()).padding(.horizontal,22).frame(height: 44).glass(22)
                    .accessibilityIdentifier("new-profile")
            }
            themeTools
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "").font(.caption).foregroundStyle(store.palette.secondary)
        }
        .padding(.vertical, 22)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, minHeight: area.size.height)
        }
        }
        .foregroundStyle(store.palette.text)
        .background(CanvasBackground(welcome: true))
        .alert(store.t("change"), isPresented: $changes) { Button("OK") {} } message: { Text(store.t("newFeatures")) }
        .sheet(isPresented: $remote) { NavigationStack { RemoteView() } }
        .alert(store.t("pin"), isPresented: Binding(get: { pinProfile != nil }, set: { if !$0 { pinProfile = nil } })) {
            SecureField(store.t("pin"), text: $pin)
            Button(store.t("check")) {
                if let p = pinProfile {
                    if store.pinMatches(p, pin) { store.select(p) } else { store.errorText = store.t("pinRejected") }
                }
                pin = ""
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
                case "favorites": ChannelCollection(mode: "favorites")
                case "local": LocalFilesView()
                default: HomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            PhoneTabs(tab: tab) { tab = $0 }
                .onChange(of: store.requestedTab) { requested in
                    guard let requested else { return }
                    store.requestedTab = nil
                    tab = requested
                }
            .onAppear { if store.mode == "lite" || UserDefaults.standard.bool(forKey: "startLive") { tab = "live" } }
            .onChange(of: store.mode) { if $0 == "lite" || tab == "favorites" { tab = "live" } }
        }
        .background(CanvasBackground())
        }
    }

}

struct PhoneTabs: View {
    @EnvironmentObject var store: AppStore
    let tab: String
    let select: (String) -> Void

    var body: some View {
            HStack {
                if store.mode != "lite" { tabButton("home", "house", store.t("home")) }
                tabButton("live", "tv", store.t("live"))
                tabButton("guide", "calendar", store.t("guide"))
                if store.mode != "lite" {
                tabButton("movies", "film", store.t("movies"))
                tabButton("series", "play.rectangle", store.t("series"))
                } else {
                    tabButton("favorites","heart.fill",store.t("favorites"))
                    Button { if tab == "settings" { store.showSettings = false } else { store.showSettings = true } } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "gear")
                            Text(store.t("settings")).font(.caption2).lineLimit(1)
                        }.frame(maxWidth: .infinity).padding(.vertical,7)
                        .background { if tab == "settings" { Capsule().fill(spectrum) } }
                    }.foregroundStyle(store.palette.text).accessibilityLabel(store.t("settings")).accessibilityIdentifier("lite-settings")
                }
            }
            .padding(.vertical, 8)
            .background(.thinMaterial,in: Capsule()).glass(34)
            .padding(.horizontal, 10).padding(.bottom,5)
    }

    private func tabButton(_ id: String, _ icon: String, _ title: String) -> some View {
        Button {
            select(id)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .foregroundStyle(tab == id ? Color.white : store.palette.text)
            .background { if tab == id { Capsule().fill(spectrum).shadow(color: .cyan.opacity(0.35), radius: 5) } }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(tab == id ? .isSelected : [])
        .accessibilityIdentifier((tab == "settings" ? "settings-tab-" : "tab-") + id)
    }
}

struct PadShell: View {
    @EnvironmentObject var store: AppStore
    @State private var section = "home"

    var body: some View {
        NavigationSplitView {
            List {
                if store.mode != "lite" { side("home", store.t("home")) }
                side("live", store.t("live"))
                side("guide", store.t("guide"))
                side("favorites", store.t("favorites"))
                side("recent", store.t("recent"))
                side("sport", store.t("sport"))
                side("multi", store.t("multi"))
                if store.mode != "lite" {
                side("movies", store.t("movies"))
                side("series", store.t("series"))
                }
                side("search", store.t("search"))
                side("remote", store.t("remote"))
                side("sources", store.t("sources"))
                side("local", store.t("local"))
            }
            .scrollContentBackground(.hidden)
            .background(CanvasBackground())
            .navigationTitle("SlyX")
            .toolbar { Button { store.showSettings = true } label: { Image(systemName: "gear") }.accessibilityLabel(store.t("settings")).keyboardShortcut(",", modifiers: .command) }
        } detail: {
            switch section {
            case "live": LiveView()
            case "guide": GuideView()
            case "movies": LibraryView(series: false)
            case "series": LibraryView(series: true)
            case "search": SearchView()
            case "favorites", "recent", "sport": ChannelCollection(mode: section)
            case "multi": MultiScreen()
            case "remote": RemoteView()
            case "sources": SourcesView()
            case "local": LocalFilesView()
            default: HomeView()
            }
        }
        .onAppear { if store.mode == "lite" || UserDefaults.standard.bool(forKey: "startLive") { section = "live" } }
        .onChange(of: store.mode) { if $0 == "lite" { section = "live" } }
    }

    private func shortcut(_ id: String) -> KeyEquivalent {
        let sections = ["home","live","guide","movies","series","search","sources","remote","favorites","recent","sport","multi","local"]
        return KeyEquivalent(Array("1234567890sml")[sections.firstIndex(of: id) ?? 0])
    }

    private func side(_ id: String, _ title: String) -> some View {
        Button(title) { section = id }
            .hoverEffect(.highlight)
            .keyboardShortcut(shortcut(id), modifiers: .command)
            .accessibilityIdentifier("side-\(id)")
    }
}
