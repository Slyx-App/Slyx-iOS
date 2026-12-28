// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("engine") private var engine = "auto"
    @State private var currentPin = ""
    @State private var newPin = ""
    @State private var importing = false
    @State private var exportURL: URL?
    @State private var shareExport = false

    var body: some View {
        NavigationStack {
            Form {
                Section(store.t("sources")) {
                    NavigationLink(store.t("sources")) { SourcesView() }
                        .accessibilityIdentifier("settings-sources")
                }
                Section(store.t("player")) {
                    Picker(store.t("player"), selection: $engine) {
                        Text(store.t("auto")).tag("auto")
                        Text("AVPlayer").tag("av")
                        Text("VLC").tag("vlc")
                    }.accessibilityIdentifier("settings-engine")
                    EqualizerPanel()
                }
                Section(store.t("language")) {
                    Picker(store.t("language"), selection: $store.language) {
                        Text("Русский").tag("ru")
                        Text("English").tag("en")
                        Text("Deutsch").tag("de")
                        Text("Українська").tag("uk")
                    }
                    .accessibilityIdentifier("settings-language")
                }
                Section(store.t("theme")) {
                    Picker(store.t("theme"), selection: $store.theme) {
                        Text(store.t("neon")).tag("neon")
                        Text(store.t("globus")).tag("globus")
                        Text(store.t("ruby")).tag("ruby")
                        Text(store.t("violet")).tag("violet")
                        Text(store.t("ocean")).tag("ocean")
                        Text(store.t("gold")).tag("gold")
                    }
                    Picker(store.t("appearance"), selection: $store.appearance) {
                        Text(store.t("dark")).tag("dark")
                        Text(store.t("light")).tag("light")
                        Text(store.t("system")).tag("system")
                    }
                    Picker(store.t("classic"), selection: $store.shell) {
                        Text(store.t("classic")).tag("classic")
                        Text(store.t("vizo")).tag("vizo")
                    }
                    Picker(store.t("full"), selection: $store.mode) {
                        Text(store.t("full")).tag("full")
                        Text(store.t("lite")).tag("lite")
                    }
                }
                Section(store.t("guide")) {
                    Toggle(store.t("wifi"), isOn: $store.wifiOnly).accessibilityIdentifier("settings-wifi")
                    Stepper("\(store.t("days")): \(store.keepDays)", value: $store.keepDays, in: 1...14)
                        .accessibilityIdentifier("settings-days")
                    Stepper(store.t("hours") + " · " + String(store.refreshHours), value: $store.refreshHours, in: 1...24)
                        .accessibilityIdentifier("settings-refresh-hours")
                }
                Section(store.t("parental")) {
                    if !store.parentalHash.isEmpty {
                        SecureField(store.t("currentPin"), text: $currentPin).accessibilityIdentifier("settings-current-pin")
                    }
                    if store.parentalMatches(currentPin) {
                    SecureField(store.t("pin"), text: $newPin).accessibilityIdentifier("settings-pin")
                    Button(store.t("save")) { store.setParentalPin(newPin); currentPin = ""; newPin = "" }
                        .accessibilityIdentifier("settings-pin-save")
                    ForEach(Array(Set(store.channels.map(\.group))).sorted(), id: \.self) { group in
                        Toggle(group, isOn: Binding(
                            get: { !store.hiddenGroups.contains(group) },
                            set: { on in
                                if on { store.hiddenGroups.removeAll { $0 == group } }
                                else if !store.hiddenGroups.contains(group) { store.hiddenGroups.append(group) }
                            }
                        ))
                        Toggle(store.t("lock") + " · " + group, isOn: Binding(
                            get: { store.lockedGroups.contains(group) },
                            set: { on in
                                if on && !store.lockedGroups.contains(group) { store.lockedGroups.append(group) }
                                if !on { store.lockedGroups.removeAll { $0 == group } }
                            }
                        ))
                    }
                }
                }
                Section(store.t("local")) {
                    NavigationLink(store.t("local")) { LocalFilesView() }
                        .accessibilityIdentifier("settings-local")
                }
                Section(store.t("export")) {
                    Text(store.t("credentials")).font(.footnote)
                    Button(store.t("export")) { exportSources() }.accessibilityIdentifier("settings-export")
                    if let exportURL {
                        ShareLink(item: exportURL) { Text(store.t("export")) }
                            .accessibilityIdentifier("settings-share")
                    }
                    Button(store.t("import")) { importing = true }.accessibilityIdentifier("settings-import")
                }
                Section(store.t("log")) {
                    if store.log.isEmpty { Text(store.t("empty")) }
                    ForEach(store.log, id: \.self) { Text($0).font(.footnote) }
                }
                Section {
                    Button(store.t("profiles")) {
                        store.currentProfile = nil
                        dismiss()
                    }
                    .accessibilityIdentifier("settings-profiles")
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.palette.bg)
            .navigationTitle(store.t("settings")).navigationBarTitleDisplayMode(.inline)
            .onDisappear { store.persistSettings() }
            .toolbar { Button(store.t("cancel")) { dismiss() }.accessibilityIdentifier("settings-close") }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result, let data = try? Data(contentsOf: url) {
                    store.importSources(data)
                }
            }
        }
    }

    private func exportSources() {
        guard let data = store.exportSources() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("slyx-sources.json")
        guard (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil else { return }
        exportURL = url
    }
}
