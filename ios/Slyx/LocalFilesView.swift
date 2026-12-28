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
                Text("Своих станций в приложении нет. Добавьте поток из своего плейлиста.")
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
    @State private var bass: Float = 0
    @State private var mid: Float = 0
    @State private var treble: Float = 0
    @State private var engineOn = false
    private let engine = AVAudioEngine()
    private let eq = AVAudioUnitEQ(numberOfBands: 3)
    private let player = AVAudioPlayerNode()
    @State private var wired = false

    var body: some View {
        VStack(alignment: .leading) {
            Text("Эквалайзер")
            slider("Низкие", $bass)
            slider("Средние", $mid)
            slider("Высокие", $treble)
            Button(engineOn ? "Выключить обработку" : "Включить обработку") { toggle() }
                .accessibilityIdentifier("eq-toggle")
        }
        .onChange(of: bass, perform: { _ in apply() })
        .onChange(of: mid, perform: { _ in apply() })
        .onChange(of: treble, perform: { _ in apply() })
    }

    private func slider(_ title: String, _ value: Binding<Float>) -> some View {
        HStack {
            Text(title).frame(width: 80, alignment: .leading)
            Slider(value: value, in: -12...12)
        }
    }

    private func toggle() {
        if engineOn {
            engine.stop()
            engineOn = false
            return
        }
        if !wired {
            engine.attach(player)
            engine.attach(eq)
            engine.connect(player, to: eq, format: nil)
            engine.connect(eq, to: engine.mainMixerNode, format: nil)
            wired = true
        }
        apply()
        do {
            try engine.start()
            player.play()
            engineOn = true
        } catch {
            engineOn = false
        }
    }

    private func apply() {
        guard eq.bands.count == 3 else { return }
        eq.bands[0].frequency = 80
        eq.bands[0].gain = bass
        eq.bands[0].bypass = false
        eq.bands[1].frequency = 1000
        eq.bands[1].gain = mid
        eq.bands[1].bypass = false
        eq.bands[2].frequency = 8000
        eq.bands[2].gain = treble
        eq.bands[2].bypass = false
    }
}
