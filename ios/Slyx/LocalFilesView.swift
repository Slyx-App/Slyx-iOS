// Copyright (C) 2026 YAi. All rights reserved.
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct LocalFilesView: View {
    @EnvironmentObject var store: AppStore
    @State private var importing = false
    @State private var files: [DeviceTrack] = []
    @State private var mode = "files"
    @State private var failed = false
    @State private var pendingDelete: DeviceTrack?
    @State private var busy = true

    private var groups: [String: [DeviceTrack]] {
        Dictionary(grouping: files) { track in
            mode == "album" ? track.album : mode == "artist" ? track.artist : ""
        }
    }

    var body: some View {
        let sections = groups
        List {
            Section(store.t("local")) {
                Button(store.t("file")) { importing = true }.accessibilityIdentifier("local-import")
                Picker(store.t("local"), selection: $mode) {
                    ForEach(["files", "album", "artist", "queue"], id: \.self) { Text(store.t($0)).tag($0) }
                }.pickerStyle(.segmented)
                if busy { ProgressView() }
                if failed { Text(store.t("fileError")).foregroundStyle(.red) }
                if !busy && (mode == "queue" ? store.queue.isEmpty : files.isEmpty) { Text(store.t("empty")) }
            }
            if mode == "queue" {
                ForEach(store.queue) { item in Button(item.name) { play(item) } }
                    .onDelete { store.queue.remove(atOffsets: $0) }
                if !store.queue.isEmpty { Button(store.t("clear")) { store.queue = [] } }
            } else {
                ForEach(sections.keys.sorted(), id: \.self) { group in
                    Section(group) {
                        ForEach(sections[group] ?? []) { track in
                            HStack {
                                Button(track.id) { play(track.movie) }.accessibilityIdentifier("local-file")
                                Spacer()
                                Button { if !store.queue.contains(track.movie) { store.queue.append(track.movie) } } label: {
                                    Image(systemName: store.queue.contains(track.movie) ? "checkmark" : "text.badge.plus")
                                }.disabled(store.queue.contains(track.movie)).accessibilityLabel(store.t("addQueue"))
                            }.buttonStyle(.borderless)
                            .swipeActions { Button(store.t("delete"), role: .destructive) { pendingDelete = track } }
                        }
                    }
                }
            }
            Section(store.t("audio")) { EqualizerPanel() }
        }
        .navigationTitle(store.t("local"))
        .alert(store.t("delete"), isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { track in
            Button(store.t("delete"), role: .destructive) {
                do {
                    try FileManager.default.removeItem(at: track.url)
                    files.removeAll { $0.id == track.id }
                    store.queue.removeAll { $0.id == track.movie.id }
                } catch { failed = true }
            }
            Button(store.t("cancel"), role: .cancel) {}
        } message: { track in Text(track.id) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .audio, .mpeg4Movie, .audiovisualContent], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task {
                busy = true
                failed = false
                do { try await Task.detached { for url in urls { try DeviceMedia.copy(url) } }.value }
                catch { failed = true }
                files = await DeviceMedia.tracks()
                busy = false
            }
        }
        .task { files = await DeviceMedia.tracks(); busy = false }
    }

    private func play(_ item: MovieItem) {
        if store.showSettings { store.showSettings = false }
        Task { try? await Task.sleep(nanoseconds: 450_000_000); store.playingMovie = item }
    }
}

struct EqualizerPanel: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("low") private var bass = 0.0
    @AppStorage("mid") private var mid = 0.0
    @AppStorage("high") private var treble = 0.0
    @AppStorage("eq") private var active = false
    @AppStorage("clarity") private var clarity = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(store.t("eq") + " · VLC", isOn: $active).accessibilityIdentifier("eq-toggle")
            if active {
                Text(store.t("soundBoost")).font(.footnote)
                slider("low", $bass)
                slider("mid", $mid)
                slider("high", $treble)
                Toggle(store.t("clarity"), isOn: $clarity).accessibilityIdentifier("eq-clarity")
            }
        }
        .padding()
    }

    private func slider(_ key: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading) {
            Text(store.t(key) + "  " + String(Int(value.wrappedValue)) + " dB")
            Slider(value: value, in: -12...12, step: 1).accessibilityLabel(store.t(key))
        }
    }
}
