// Copyright (C) 2026 YAi. All rights reserved.
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct LocalFilesView: View {
    @EnvironmentObject var store: AppStore
    @State private var importing = false
    @State private var files: [URL] = []
    @State private var radioURL = ""

    var body: some View {
        List {
            Section(store.t("local")) {
                Button(store.t("file")) { importing = true }
                    .accessibilityIdentifier("local-import")
                if files.isEmpty {
                    Text(store.t("empty")).foregroundStyle(store.palette.secondary)
                }
                ForEach(files, id: \.path) { url in
                    Button(url.lastPathComponent) {
                        store.playingMovie = MovieItem(id: url.path, name: url.lastPathComponent, group: store.t("local"), url: url.absoluteString, poster: "", plot: "", series: false, watched: false, position: 0)
                    }
                    .accessibilityIdentifier("local-file")
                }
            }
            Section(store.t("radio")) {
                Text(store.t("radioHint"))
                    .font(.footnote)
                TextField(store.t("url"), text: $radioURL)
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("radio-url")
                Button(store.t("player")) {
                    guard let url = URL(string: radioURL), url.scheme != nil else { return }
                    store.playingMovie = MovieItem(id: radioURL, name: store.t("radio"), group: store.t("radio"), url: radioURL, poster: "", plot: "", series: false, watched: false, position: 0)
                }
                .disabled(URL(string: radioURL)?.scheme == nil)
                .accessibilityIdentifier("radio-play")
            }
            Section(store.t("audio")) {
                EqualizerPanel()
            }
        }
        .navigationTitle(store.t("local"))
        .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .audio, .mpeg4Movie]) { result in
            if case .success(let url) = result {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let destDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("media", isDirectory: true)
                try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
                let dest = destDir.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                    files.append(dest)
                }
            }
        }
        .onAppear { reload() }
    }

    private func reload() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("media", isDirectory: true)
        files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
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
