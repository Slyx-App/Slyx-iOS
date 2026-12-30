// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("reconnectCount") private var reconnectCount = 2
    @AppStorage("preferredAudio") private var preferredAudio = "auto"
    @AppStorage("preferredSubs") private var preferredSubs = "auto"
    @AppStorage("engine") private var engine = "auto"
    @State private var currentPin = ""
    @State private var newPin = ""
    @AppStorage("autoProfile") private var autoProfile = ""
    @AppStorage("noPreview") private var noPreview = false
    @AppStorage("archiveOffset") private var archiveOffset = 0
    @AppStorage("guideOffset") private var guideOffset = 0
    @State private var importing = false
    @State private var importMessage = ""
    @State private var exportURL: URL?

    @Environment(\.horizontalSizeClass) private var width
    @State private var query = ""
    @AppStorage("vizoRows") private var rows = false
    @AppStorage("vizoBorder") private var borders = true
    @AppStorage("vizoArt") private var art = true
    @AppStorage("vizoGroups") private var groups = true
    @AppStorage("tiles") private var tiles = false
    @AppStorage("startLive") private var startLive = false
    @AppStorage("reduceMotion") private var reduceMotion = false
    @AppStorage("largerText") private var largerText = false
    private let items = [
        ("quick","bolt.fill"), ("start","person.2.fill"), ("sources","square.stack.3d.up.fill"),
        ("theme","paintpalette.fill"), ("layout","rectangle.grid.2x2"), ("player","play.rectangle.fill"),
        ("audio","waveform"), ("guide","calendar"), ("parental","lock.fill"), ("language","globe"),
        ("remote","appletvremote.gen1"), ("local","folder.fill"), ("export","square.and.arrow.up"),
        ("log","text.alignleft"), ("about","info.circle.fill")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if store.mode == "lite" {
                        Picker(store.t("full"), selection: $store.mode) {
                            Text(store.t("full")).tag("full")
                            Text(store.t("lite")).tag("lite")
                        }.pickerStyle(.segmented).padding(10).glass().accessibilityIdentifier("lite-mode")
                    }
                    TextField(store.t("search"), text: $query).padding(14).glass().accessibilityIdentifier("settings-search")
                    if let profile = store.currentProfile {
                        NavigationLink { page("start") } label: {
                            HStack {
                                Text(String(profile.name.prefix(1))).font(.title2.bold()).frame(width: 50,height: 50).background(.teal.gradient, in: Circle())
                                VStack(alignment: .leading) {
                                    Text(store.profileLabel(profile)).font(.headline)
                                    Text(store.t("profiles")).font(.caption)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.padding(14).glass()
                        }.buttonStyle(.plain)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: store.mode == "lite" ? 280 : 148), spacing: 10)], spacing: 12) {
                        ForEach(items.indices, id: \.self) { i in
                            let item = items[i]
                            if store.t(item.0).matchesQuery(query) && (store.currentProfile != nil || !["sources","export","parental","guide"].contains(item.0)) { tile(item.0, item.1, i) }
                        }
                    }
                }.padding()
            }
            .background(CanvasBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text(store.t("settings")).font(.title.bold()).accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 40,height: 40).glass(22) }
                        .accessibilityLabel(store.t("cancel")).accessibilityIdentifier("settings-close")
                }
            }
        }
        .safeAreaInset(edge: .bottom,spacing: 0) {
            if width == .compact && store.currentProfile != nil {
                PhoneTabs(tab: "settings") { selected in
                    store.requestedTab = selected
                    dismiss()
                }
            }
        }
        .onDisappear { store.persistSettings() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { importMessage = store.importSources(data) } else { importMessage = store.t("fileError") }
            }
        }
    }

    private func tile(_ key: String, _ symbol: String, _ index: Int) -> some View {
        let colors: [Color] = [.blue,.indigo,.pink,.teal,.orange]
        return NavigationLink { page(key) } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 34,height: 34).foregroundStyle(.white)
                    .background(colors[index % colors.count].gradient, in: RoundedRectangle(cornerRadius: 10))
                Text(store.t(key)).font(.subheadline.bold()).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if store.mode == "lite" { Image(systemName: "chevron.right").font(.caption) }
            }.padding(12).frame(maxWidth: .infinity, minHeight: store.mode == "lite" ? 52 : 74).glass()
        }.buttonStyle(.plain).accessibilityIdentifier("settings-" + key)
    }

    @ViewBuilder private func page(_ key: String) -> some View {
        switch key {
        case "sources": SourcesView()
        case "remote": RemoteView()
        case "local": LocalFilesView()
        default:
            Form {
                Group {
                switch key {
                case "quick":
                    Picker(store.t("full"), selection: $store.mode) {
                        Text(store.t("full")).tag("full")
                        Text(store.t("lite")).tag("lite")
                    }.pickerStyle(.segmented).accessibilityIdentifier("quick-mode")
                    settingSwitch("startLive", "play.rectangle.fill", .orange, $startLive)
                    settingSwitch("reduceMotion", "bolt.fill", .cyan, $reduceMotion)
                    settingSwitch("preview", "tv.fill", .indigo, Binding(get: { !noPreview }, set: { noPreview = !$0 }))
                case "layout":
                    if store.shell == "vizo" {
                        Toggle(store.t("vizoRows"), isOn: $rows)
                        Toggle(store.t("vizoBorder"), isOn: $borders)
                        Toggle(store.t("vizoArt"), isOn: $art)
                        Toggle(store.t("vizoGroups"), isOn: $groups)
                    } else { Toggle(store.t("tile"), isOn: $tiles) }
                    Toggle(store.t("textSize"), isOn: $largerText)
                case "audio": EqualizerPanel()
                case "player": playerPage
                case "language": languagePage
                case "theme": themePage
                case "guide": guidePage
                case "parental": parentalPage
                case "export": exportPage
                case "log": logPage
                case "about": aboutPage
                case "start": startPage
                default: EmptyView()
                }
                }.listRowBackground(GlassSurface(radius: 15).padding(.vertical,2)).listRowSeparator(.hidden)
            }
            .scrollContentBackground(.hidden)
            .background(CanvasBackground())
            .navigationTitle(store.t(key)).navigationBarTitleDisplayMode(.large)
            .onDisappear { store.persistSettings(); currentPin = ""; newPin = "" }
        }
    }

    private func settingSwitch(_ key: String, _ symbol: String, _ color: Color, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(color.gradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.t(key)).font(.subheadline.bold())
                    Text(store.t(key + "Help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(.vertical, 8)
        }.tint(.cyan)
    }

    private var playerPage: some View {
        Section(store.t("player")) {
            Picker(store.t("player"), selection: $engine) {
                Text(store.t("auto")).tag("auto")
                Text("AVPlayer").tag("av")
                Text("VLC").tag("vlc")
            }.accessibilityIdentifier("settings-engine")
            if engine == "auto" { Text(store.t("autoEngineHelp")).font(.caption).foregroundStyle(.secondary) }
            settingSwitch("preview", "tv.fill", .indigo, Binding(get: { !noPreview }, set: { noPreview = !$0 })).accessibilityIdentifier("settings-preview")
            trackPreference("preferredAudio", $preferredAudio)
            trackPreference("preferredSubs", $preferredSubs)
            Stepper(store.t("reconnectCount") + " · " + String(reconnectCount), value: $reconnectCount, in: 0...6)
                .accessibilityIdentifier("reconnect-count")
            EqualizerPanel()
        }
    }

    private func trackPreference(_ key: String, _ value: Binding<String>) -> some View {
        Picker(store.t(key), selection: value) {
            Text(store.t("auto")).tag("auto")
            if key == "preferredSubs" { Text(store.t("off")).tag("off") }
            Text("Русский").tag("ru")
            Text("English").tag("en")
            Text("Deutsch").tag("de")
            Text("Українська").tag("uk")
        }.accessibilityIdentifier(key)
    }

    private var languagePage: some View {
        Section(store.t("language")) {
            Picker(store.t("language"), selection: $store.language) {
                Text("Русский").tag("ru")
                Text("English").tag("en")
                Text("Deutsch").tag("de")
                Text("Українська").tag("uk")
            }
            .accessibilityIdentifier("settings-language")
        }
    }

    private func swatch(_ name: String) -> some View {
        let color = Theme.palette(name: name, dark: true).accent
        let paint = name == "neon" ? spectrum : LinearGradient(colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing)
        let active = store.theme == name
        return Button { store.theme = name } label: {
            VStack(spacing: 6) {
                Capsule().fill(paint).frame(height: 27)
                    .overlay { if active { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                Text(store.t(name)).font(.caption.bold()).foregroundStyle(store.palette.text)
            }.padding(7).background(active ? Color.white.opacity(0.15) : Color.clear,in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).accessibilityIdentifier("theme-" + name)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var themePage: some View {
        Section(store.t("theme")) {
            LookSelector()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                ForEach(["neon","globus","ruby","violet","ocean","gold"], id: \.self) { name in
                    swatch(name)
                }
            }.padding(.vertical, 6)
            Picker(store.t("appearance"), selection: $store.appearance) {
                Text(store.t("dark")).tag("dark")
                Text(store.t("light")).tag("light")
                Text(store.t("system")).tag("system")
            }
            if store.shell == "vizo" { Toggle(store.t("vizoRows"), isOn: $rows) }
            else { Toggle(store.t("tile"), isOn: $tiles) }
            Picker(store.t("full"), selection: $store.mode) {
                Text(store.t("full")).tag("full")
                Text(store.t("lite")).tag("lite")
            }.accessibilityIdentifier("settings-mode")
        }
    }

    private var guidePage: some View {
        Section(store.t("guide")) {
            NavigationLink(store.t("guideCoverage")) { CoverageView() }.accessibilityIdentifier("guide-coverage")
            Picker(store.t("guideMode"), selection: $store.refreshMode) {
                Text(store.t("guideManual")).tag("manual")
                Text(store.t("guideDaily")).tag("daily")
                Text(store.t("guideInterval")).tag("interval")
                Text(store.t("guideWeek")).tag("weekly")
            }.accessibilityIdentifier("guide-mode")
            HStack(spacing: 12) {
                Image(systemName: "wifi").foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(.blue.gradient, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(store.t("wifi")).font(.subheadline.bold()).accessibilityHidden(true)
                Spacer(minLength: 4)
                Toggle(store.t("wifi"), isOn: $store.wifiOnly)
                    .labelsHidden().accessibilityLabel(store.t("wifi"))
                    .accessibilityIdentifier("settings-wifi")
            }.padding(.vertical, 6)
            if store.refreshMode == "weekly" { NavigationLink(store.t("guideWeek")) { WeekPlan() } }
            if store.refreshMode == "daily" {
                DatePicker(store.t("guideDaily"), selection: Binding(get: {
                    Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(store.refreshMinute) * 60)
                }, set: {
                    let parts = Calendar.current.dateComponents([.hour,.minute], from: $0)
                    store.refreshMinute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                }), displayedComponents: .hourAndMinute)
            }
            Stepper(store.t("guideShift") + " · " + String(guideOffset), value: $guideOffset, in: -720...720, step: 15)
            Stepper(store.t("archiveShift") + " · " + String(archiveOffset), value: $archiveOffset, in: -720...720, step: 15)
            Button(store.t("refreshAll")) { Task { await store.refreshEnabled() } }.disabled(store.loading)
            if let progress = store.refreshProgress { ProgressView(value: progress) } else if store.loading { ProgressView() }
            if !store.refreshStatus.isEmpty { Text(store.refreshStatus).font(.footnote) }
            Button(store.t("guideClear"), role: .destructive) { store.clearGuide() }.disabled(store.programmes.isEmpty)
            Stepper("\(store.t("days")): \(store.keepDays)", value: $store.keepDays, in: 1...14)
                .accessibilityIdentifier("settings-days")
            Stepper(store.t("hours") + " · " + String(store.refreshHours), value: $store.refreshHours, in: 1...72)
                .accessibilityIdentifier("settings-refresh-hours")
            Text(store.t("refreshForeground")).font(.footnote)
        }
    }

    private var parentalPage: some View {
        Section(store.t("parental")) {
            if !store.parentalHash.isEmpty {
                SecureField(store.t("currentPin"), text: $currentPin).accessibilityIdentifier("settings-current-pin")
            }
            if store.parentalMatches(currentPin) {
            SecureField(store.t("pin"), text: $newPin).accessibilityIdentifier("settings-pin")
            Button(store.t("save")) { store.setParentalPin(newPin); currentPin = ""; newPin = "" }
                .accessibilityIdentifier("settings-pin-save")
            NavigationLink(store.t("channel")) { ChannelProtection() }
                    .accessibilityIdentifier("settings-channel-lock")
            ForEach(store.index.protectionGroups, id: \.self) { group in
                Toggle(store.groupName(group), isOn: Binding(
                    get: { !store.hiddenGroups.contains(group) },
                    set: { on in
                        if on { store.hiddenGroups.removeAll { $0 == group } }
                        else if !store.hiddenGroups.contains(group) { store.hiddenGroups.append(group) }
                    }
                ))
                if !store.parentalHash.isEmpty {
                Toggle(store.t("lock") + " · " + store.groupName(group), isOn: Binding(
                    get: { store.lockedGroups.contains(group) },
                    set: { on in
                        if on && !store.lockedGroups.contains(group) { store.lockedGroups.append(group) }
                        if !on { store.lockedGroups.removeAll { $0 == group } }
                    }
                ))
            }
        }
        }
        }
    }

    private var exportPage: some View {
        Section(store.t("export")) {
            Text(store.t("credentials")).font(.footnote)
            Button(store.t("export")) { exportSources() }.accessibilityIdentifier("settings-export")
            if let exportURL {
                ShareLink(item: exportURL) { Text(store.t("export")) }
                    .accessibilityIdentifier("settings-share")
            }
            if !importMessage.isEmpty { Text(importMessage) }
            Button(store.t("import")) { importing = true }.accessibilityIdentifier("settings-import")
        }
    }

    private var logPage: some View {
        Section(store.t("log")) {
            if !store.log.isEmpty { ShareLink(item: store.log.joined(separator: "\n")) { Text(store.t("shareLog")) } }
            if store.log.isEmpty { Text(store.t("empty")) }
            ForEach(store.log, id: \.self) { Text($0).font(.footnote) }
        }
    }

    private var aboutPage: some View {
        Section(store.t("about")) {
            Brand().frame(maxWidth: .infinity)
            Text("SlyX Player " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
            DisclosureGroup(store.t("change")) { Text(store.t("newFeatures")) }
            Text("MobileVLCKit 3.7.5 · LGPL 2.1").font(.footnote)
        }
    }

    private var startPage: some View {
        Section(store.t("start")) {
            if let profile = store.currentProfile, (profile.pin ?? "").isEmpty {
                Toggle(store.t("profileAuto"), isOn: Binding(get: { autoProfile == profile.id }, set: { autoProfile = $0 ? profile.id : "" }))
            }
            if let profile = store.currentProfile, !profile.guest {
                NavigationLink(store.t("profileEdit")) { ProfileEditor(profile: profile) }
                    .accessibilityIdentifier("profile-edit")
            }
            HiddenProfiles()
            Button(store.t("profileChange")) {
                store.pausePreview()
                store.currentProfile = nil
                store.channels = []; store.movies = []; store.recent = []
                dismiss()
            }
            .accessibilityIdentifier("settings-profiles")
        }
    }

    private func exportSources() {
        guard let data = store.exportSources() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("slyx-sources.json")
        guard (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil else { return }
        exportURL = url
    }
}

private struct ChannelProtection: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""

    @State private var results = [ChannelItem]()

    var body: some View {
        List(query.isEmpty ? store.channels : results) { item in
            VStack(alignment: .leading) {
                Text(item.name).font(.headline)
                Toggle(store.t("hide"), isOn: Binding(get: { item.hidden }, set: {
                    store.setProtection(item, hidden: $0, locked: item.locked)
                }))
                if !store.parentalHash.isEmpty {
                Toggle(store.t("locked"), isOn: Binding(get: { item.locked }, set: {
                    store.setProtection(item, hidden: item.hidden, locked: $0)
                }))
                }
            }
        }
        .searchable(text: $query)
        .scrollContentBackground(.hidden).background(CanvasBackground())
        .task(id: [query, store.index.identity.uuidString]) {
            guard !query.isEmpty else { results = []; return }
            let needle = query, channels = store.channels
            do { try await Task.sleep(nanoseconds: 120_000_000) } catch { return }
            let filtered = await Task.detached { channels.filter { $0.name.matchesQuery(needle) } }.value
            if !Task.isCancelled { results = filtered }
        }
        .navigationTitle(store.t("parental"))
    }
}

private struct HiddenProfiles: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        DisclosureGroup(store.t("hidden")) {
            ForEach(store.profiles.filter { !$0.guest }) { profile in
                Toggle(profile.name, isOn: Binding(get: { store.hiddenProfileIDs.contains(profile.id) }, set: { hidden in
                    store.hiddenProfileIDs.removeAll { $0 == profile.id }
                    if hidden { store.hiddenProfileIDs.append(profile.id) }
                }))
            }
        }
    }
}

private struct ProfileEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let profile: Profile
    @State private var name = ""
    @State private var pin = ""
    @State private var replacement = ""
    @State private var remove = false
    @State private var invalid = false

    var body: some View {
        Form {
            TextField(store.t("name"), text: $name)
            if !(profile.pin ?? "").isEmpty {
                SecureField(store.t("currentPin"), text: $pin)
                Toggle(store.t("pinRemove"), isOn: $remove)
            }
            if !remove { SecureField(store.t("pinNew"), text: $replacement) }
            if invalid { Text(store.t("pinRejected")).foregroundStyle(.red) }
            Button(store.t("save")) {
                if store.editProfile(profile, current: pin, name: name, replacement: replacement, remove: remove) {
                    dismiss()
                } else { invalid = true; pin = "" }
            }.accessibilityIdentifier("profile-save")
        }.scrollContentBackground(.hidden).background(CanvasBackground()).onAppear { name = profile.name }
        .navigationTitle(store.t("profileEdit"))
    }
}
