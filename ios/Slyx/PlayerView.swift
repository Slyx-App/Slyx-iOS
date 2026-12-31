// Copyright (C) 2026 YAi. All rights reserved.
import AVFoundation
import AVKit
import MediaPlayer
import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let title: String
    let url: String
    let isLive: Bool

    @State private var player = AVPlayer()
    @State private var overlay = true
    @State private var locked = false
    @State private var aspect = "fit"
    @State private var sleepMinutes = 0
    @State private var status = ""
    @State private var retries = 0
    @State private var useVlc = false
    @State private var pip: AVPictureInPictureController?
    @State private var layerView: PlayerLayerView?
    @State private var vlc = VlcBox()
    @State private var progress: Double = 0
    @State private var clock = ""

    @State private var track = ""
    @State private var tone = false
    @State private var manuallyPaused = false
    @State private var stallSeconds = 0
    @State private var wasRunning = false
    @State private var playbackID = UUID()
    @State private var elapsed = 0.0
    @State private var duration = 0.0
    @State private var dragging = false
    @State private var videoReady = false
    #if DEBUG
    @State private var firstFixtureTime: Double?
    @State private var heldFixtureFrame = false
    private let holdFixture = CommandLine.arguments.contains("-hold-fixture-frame")
    #endif
    @State private var started = Date()
    @State private var firstFrame: Int?
    @AppStorage("compressor") private var compressor = false
    @State private var resumed = false
    @State private var sleepTask: Task<Void, Never>?
    @State private var mediaKey = ""
    @AppStorage("reconnectCount") private var reconnectCount = 2
    @AppStorage("preferredAudio") private var preferredAudio = "auto"
    @AppStorage("preferredSubs") private var preferredSubs = "auto"
    @State private var trackPreferencesSet = false
    @AppStorage("engine") private var engine = "auto"
    @AppStorage("eq") private var equalized = false

    var body: some View {
        videoCanvas
            .background(Color.black.ignoresSafeArea())
            .sheet(isPresented: $tone, onDismiss: updateSound) { soundPanel }
        .onAppear {
            if let movie = store.playingMovie { mediaKey = store.positionKey(movie.id) }
            start()
        }
        .task {
            while !Task.isCancelled {
                tick()
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
        }
        .onChange(of: title) { _ in publishNowPlaying() }
        .onDisappear {
            saveTime()
            sleepTask?.cancel()
            player.pause()
            vlc.stop()
            clearRemote()
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { event in
            if !useVlc, let current = event.object as? AVPlayerItem, current === player.currentItem,
               let item = store.playingMovie, item.url == url { store.nextInQueue(after: item.id) }
        }
        .statusBarHidden(true)
    }

    private var videoCanvas: some View {
        GeometryReader { bounds in
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                if useVlc {
                    VlcSurface(url: url, box: vlc).id(playbackID).scaleEffect(aspect == "fill" ? 1.25 : 1)
                } else {
                    PlayerLayerSurface(player: player, fill: aspect == "fill") { view in
                        layerView = view
                        if AVPictureInPictureController.isPictureInPictureSupported() {
                            pip = AVPictureInPictureController(playerLayer: view.playerLayer)
                        }
                    }
                }
            }
            .frame(width: bounds.size.width, height: bounds.size.height)
            .clipped()
            .gesture(DragGesture().onEnded { value in
                guard !locked, isLive else { return }
                if value.translation.width < -40 { zap(1) }
                if value.translation.width > 40 { zap(-1) }
            })
            .onTapGesture { if !locked { overlay.toggle() } }
            if locked {
                VStack {
                    Spacer()
                    Button(store.t("unlock")) { locked = false }
                        .padding()
                        .accessibilityIdentifier("player-unlock")
                }
            }
        }
        .frame(width: bounds.size.width, height: bounds.size.height)
        .overlay(alignment: .top) { if overlay && !locked { headerBar } }
        .overlay(alignment: .bottom) { if overlay && !locked { controlBar } }
        }
    }

    private func updateSound() {
        let restart = useVlc ? (vlc.compression != (equalized && compressor)) : equalized
        if restart { saveTime(); start() } else { vlc.applyTone() }
    }

    private var streamSize: CGSize {
        if useVlc { return vlc.videoSize }
        return player.currentItem?.presentationSize ?? CGSize.zero
    }

    private var soundPanel: some View {
        ScrollView {
            EqualizerPanel()
            streamStats
        }.presentationDetents([.large])
    }

    private var streamStats: some View {
        let size = streamSize
        let dimensions = String(Int(size.width)) + " × " + String(Int(size.height))
        let identifier = useVlc && vlc.hasSelectedAudio ? "audio-track-active" : "stream-engine"
        return VStack(alignment: .leading, spacing: 10) {
            Text(store.t("videoStats")).font(.headline)
            Text(engineName).accessibilityIdentifier(identifier)
            if size.width > 0 { Text(store.t("videoSize") + " · " + dimensions) }
            if let value = firstFrame { Text(store.t("firstFrame") + " · " + String(value)) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding()
    }

    private var headerBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.title3.bold())
            }
            .accessibilityIdentifier("player-close")
            .accessibilityLabel(store.t("cancel"))
            if let channel = store.playing { StationIcon(channel: channel) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1).accessibilityIdentifier("player-title")
                Text(engineName).accessibilityIdentifier(outputIdentifier).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            Button { tone = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }.accessibilityLabel(store.t("eq")).accessibilityIdentifier("player-eq")

        }
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
        .padding(8)
    }

    private var liveTimeline: some View {
        let event = store.playing.flatMap { store.currentProgramme($0.id) }
        return HStack(spacing: 9) {
            if let event, isLive { Text(timeLabel(max(0, Date().timeIntervalSince1970 - event.start))) }
            ProgressView(value: progress).tint(.cyan).accessibilityIdentifier("player-progress")
            if let event, isLive { Text(timeLabel(max(0, event.stop - event.start))) }
        }.font(.caption.monospacedDigit())
    }

    private var programmeTime: String {
        guard isLive, let station = store.playing, let event = store.currentProgramme(station.id) else { return clock }
        let start = Date(timeIntervalSince1970: event.start).formatted(date: .omitted, time: .shortened)
        let end = Date(timeIntervalSince1970: event.stop).formatted(date: .omitted, time: .shortened)
        return start + " – " + end
    }

    private var controlBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !status.isEmpty {
                Text(status).foregroundStyle(.white).accessibilityAddTraits(.isStaticText)
                Button(store.t("retry")) { retries = 0; start() }.accessibilityIdentifier("player-retry")
            }
            HStack(alignment: .bottom) {
                if let channel = store.playing { StationIcon(channel: channel) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundStyle(Color(red: 0.36, green: 0.83, blue: 0.65))
                    Text(isLive ? (store.playing.flatMap { store.currentProgramme($0.id)?.title } ?? title) : title).font(.title3.bold()).foregroundStyle(.white).lineLimit(1)
                    Text([programmeTime,track,sleepMinutes > 0 ? "☾ " + String(sleepMinutes) : ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption2).foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                if isLive {
                    Text(store.t("onAir")).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.red).clipShape(Capsule())
                }
            }
            if !isLive && duration > 0 {
                HStack {
                    Text(timeLabel(elapsed))
                    Slider(value: $elapsed, in: 0...max(1,duration), onEditingChanged: { editing in
                        dragging = editing
                        if !editing {
                            if useVlc { vlc.seek(elapsed) } else { player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600)) }
                        }
                    }).accessibilityLabel(title).accessibilityIdentifier("player-progress")
                    Text(timeLabel(duration))
                }.font(.caption.monospacedDigit())
            } else {
                liveTimeline
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    control((useVlc ? vlc.running : player.rate > 0) ? "pause.fill" : "play.fill", "player-play") { togglePlay() }
                    if isLive {
                    control("backward.end.fill", "player-prev") { zap(-1) }
                    control("forward.end.fill", "player-next") { zap(1) }
                    }
                    if let movie = store.playingMovie, store.followingEpisode(movie.id) != nil {
                        control("forward.end.fill", "player-next") { store.nextInQueue(after: movie.id) }
                    } else if let movie = store.playingMovie, let index = store.queue.firstIndex(of: movie), index + 1 < store.queue.count {
                        control("forward.end.fill", "player-nextTrack") { store.nextInQueue(after: movie.id) }
                    }
                    control("list.bullet", "player-audio") { Task { await cycleAudio() } }
                    if store.playing != nil {
                    control(store.channels.first(where: { $0.id == store.playing?.id })?.favorite == true ? "heart.fill" : "heart", "player-fav") {
                        if let channel = store.playing { store.toggleFavorite(channel) }
                    }
                    }
                    control("captions.bubble", "player-subs") { Task { await cycleSubs() } }
                    control("aspectratio", "player-aspect") { aspect = aspect == "fit" ? "fill" : "fit" }
                    control("lock", "player-lock") { locked = true }
                    control(sleepMinutes == 0 ? "moon" : "moon.fill", "player-sleep") { armSleep() }
                    if !useVlc && pip != nil {
                    control("pip", "player-pip") { pip?.startPictureInPicture() }
                    }
                    AirPlayButton().frame(width: 42, height: 42).accessibilityIdentifier("player-airplay")
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 48)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .padding(.top, 10)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.62), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom).padding(.top,-36))
    }

    private func control(_ icon: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .frame(width: 42, height: 42)
                .glass(22)
                .background(Circle().fill(LinearGradient(colors: id == "player-play" ? [.cyan,.indigo] : [.cyan.opacity(0.32),.indigo.opacity(0.36)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
        .accessibilityIdentifier(id)
        .accessibilityLabel(store.t(id == "player-next" ? (isLive ? "nextChannel" : "next") : id == "player-prev" ? "previousChannel" : String(id.dropFirst(7))))
        .hoverEffect(.highlight)
    }

    private var outputIdentifier: String {
        #if DEBUG
        if useVlc && heldFixtureFrame { return "fixture-frame-held" }
        #endif
        return videoReady ? "video-ready-" + engineName : "video-waiting"
    }

    #if DEBUG
    // Keep a decoded frame available while XCTest takes a snapshot on a busy simulator.
    // Require two clock samples during actual video playback before pausing the fixture.
    private func captureFixtureFrame() {
        guard holdFixture, useVlc, videoReady, !heldFixtureFrame,
              let movie = store.playingMovie, movie.id.hasPrefix("fixture-") else { return }
        let current = vlc.elapsed
        guard let initial = firstFixtureTime else { firstFixtureTime = current; return }
        guard current >= initial + 1, current >= 3 else { return }
        manuallyPaused = true
        vlc.pause()
        heldFixtureFrame = true
    }
    #endif

    private var engineName: String {
        useVlc ? "VLC" : "AVPlayer"
    }

    private func timeLabel(_ seconds: Double) -> String {
        let value = Int(max(0, seconds))
        if value < 3600 { return String(format: "%02d:%02d", value / 60, value % 60) }
        return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
    }

    private func start() {
        status = ""
        stallSeconds = 0
        started = Date()
        firstFrame = nil
        #if DEBUG
        firstFixtureTime = nil
        heldFixtureFrame = false
        #endif
        videoReady = false
        trackPreferencesSet = false
        manuallyPaused = false
        wasRunning = false
        resumed = false
        if useVlc { vlc.stop(); playbackID = UUID() }
        guard let media = URL(string: url) else { status = store.t("noStream"); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if (engine == "vlc" || equalized || (engine == "auto" && needsSecondEngine(url))) && VlcEngine.available {
            useVlc = true
            player.pause()
            publishNowPlaying()
            return
        }
        useVlc = false
        vlc.stop()
        if isLive, let prepared = store.preparedPlayer(url), retries == 0, prepared.currentItem != nil {
            player = prepared
            player.play()
            publishNowPlaying()
            return
        }
        let item = AVPlayerItem(url: media)
        player.replaceCurrentItem(with: item)
        if !mediaKey.isEmpty {
            let time = UserDefaults.standard.double(forKey: mediaKey)
            if time > 0 { player.seek(to: CMTime(seconds: time, preferredTimescale: 600)) }
        }
        player.play()
        publishNowPlaying()
    }

    private func togglePlay() {
        manuallyPaused = useVlc ? vlc.running : player.rate > 0
        if useVlc { vlc.toggle(); return }
        if player.rate == 0 { player.play() } else { player.pause() }
    }

    private func saveTime() {
        guard !mediaKey.isEmpty, !useVlc || resumed else { return }
        let time = useVlc ? vlc.elapsed : player.currentTime().seconds
        if time.isFinite && time > 0 {
            UserDefaults.standard.set(progress >= 0.98 ? 0 : time, forKey: mediaKey)
        }
    }

    private func tick() {
        videoReady = useVlc ? vlc.videoReady : (layerView?.playerLayer.isReadyForDisplay == true && player.currentTime().seconds > 0.2)
        if videoReady && firstFrame == nil { firstFrame = Int(Date().timeIntervalSince(started) * 1000) }
        #if DEBUG
        if holdFixture { captureFixtureFrame() }
        #endif
        if useVlc && !resumed && vlc.elapsed > 0 && !mediaKey.isEmpty {
            resumed = true
            let saved = UserDefaults.standard.double(forKey: mediaKey)
            if saved > 0 { vlc.seek(saved) }
        } else if !useVlc || resumed { saveTime() }
        let playingNow = useVlc ? vlc.running : player.timeControlStatus == .playing
        if playingNow && !trackPreferencesSet {
            trackPreferencesSet = true
            Task { await applyPreferences() }
        }
        if playingNow { wasRunning = true; stallSeconds = 0 }
        if !isLive && !dragging {
            let time = useVlc ? vlc.elapsed : player.currentTime().seconds
            let length = useVlc ? vlc.duration : (player.currentItem?.duration.seconds ?? 0)
            if time.isFinite && length.isFinite && length > 0 {
                duration = length
                elapsed = min(length, max(0, time))
                progress = elapsed / length
            }
        }
        if useVlc && wasRunning && vlc.ended && !isLive, let item = store.playingMovie, item.url == url {
            wasRunning = false
            manuallyPaused = true
            store.nextInQueue(after: item.id)
        }
        let stalledVideo = !isLive && wasRunning && (useVlc ? !vlc.ended : player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        if !manuallyPaused && !playingNow && status.isEmpty && (isLive || !wasRunning || stalledVideo) {
            stallSeconds += 1
            if stallSeconds >= 15 {
                if retries < reconnectCount { retries += 1; start() }
                else if !useVlc && engine == "auto" { player.pause(); useVlc = true; stallSeconds = 0 }
                else { status = store.t("failed") }
            }
        }
        clock = Date().formatted(date: .omitted,time: .shortened)
        if !isLive, !useVlc, let item = player.currentItem, item.duration.seconds.isFinite, item.duration.seconds > 0 {
            progress = min(1, max(0, player.currentTime().seconds / item.duration.seconds))
        } else if isLive {
            if let ch = store.playing, let show = store.currentProgramme(ch.id) { progress = min(1, max(0, (Date().timeIntervalSince1970 - show.start) / max(1, show.stop - show.start))) } else { progress = 0 }
        }
    }

    private func zap(_ delta: Int) {
        let list = store.visibleChannels().filter { !$0.locked && !store.lockedGroups.contains($0.group) }
        guard let current = store.playing, let idx = list.firstIndex(where: { $0.id == current.id }), !list.isEmpty else { return }
        let next = list[(idx + delta + list.count) % list.count]
        store.openChannel(next)
    }

    @MainActor private func applyPreferences() async {
        if useVlc {
            vlc.prefer(audio: preferredAudio, subtitles: preferredSubs)
            return
        }
        guard let item = player.currentItem else { return }
        let preferences: [(AVMediaCharacteristic, String)] = [(.audible, preferredAudio), (.legible, preferredSubs)]
        for (kind, language) in preferences where language != "auto" {
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: kind), item === player.currentItem else { continue }
            if language == "off" { item.select(nil, in: group); continue }
            if let option = group.options.first(where: { ($0.extendedLanguageTag ?? $0.locale?.identifier ?? "").hasPrefix(language) }) {
                item.select(option, in: group)
            }
        }
    }

    @MainActor private func cycleAudio() async {
        if useVlc { vlc.cycleAudio(); track = vlc.audioName ?? store.t("noTracks"); return }
        guard let item = player.currentItem, let group = try? await item.asset.loadMediaSelectionGroup(for: .audible), item === player.currentItem else { track = store.t("noTracks"); return }
        defer { track = item.currentMediaSelection.selectedMediaOption(in: group)?.displayName ?? store.t("off") }
        let current = item.currentMediaSelection.selectedMediaOption(in: group)
        let options = group.options
        guard !options.isEmpty else { return }
        guard let current, let i = options.firstIndex(of: current) else {
            if let first = options.first { item.select(first, in: group) }
            return
        }
        item.select(options[(i + 1) % options.count], in: group)
    }

    @MainActor private func cycleSubs() async {
        if useVlc { vlc.cycleSubs(); track = vlc.subtitleName ?? store.t("off"); return }
        guard let item = player.currentItem, let group = try? await item.asset.loadMediaSelectionGroup(for: .legible), item === player.currentItem else { track = store.t("noTracks"); return }
        defer { track = item.currentMediaSelection.selectedMediaOption(in: group)?.displayName ?? store.t("off") }
        let current = item.currentMediaSelection.selectedMediaOption(in: group)
        if let current, let i = group.options.firstIndex(of: current), i + 1 < group.options.count {
            item.select(group.options[i + 1], in: group)
        } else if current != nil {
            item.select(nil, in: group)
        } else if let first = group.options.first {
            item.select(first, in: group)
        }
    }

    private func armSleep() {
        sleepMinutes = sleepMinutes == 0 ? 15 : 0
        sleepTask?.cancel()
        guard sleepMinutes > 0 else { return }
        sleepTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(sleepMinutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            manuallyPaused = true
            if useVlc { vlc.pause() } else { player.pause() }
            sleepMinutes = 0
        }
    }

    private func clearRemote() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func publishNowPlaying() {
        clearRemote()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
        ]
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in DispatchQueue.main.async { manuallyPaused = false; useVlc ? vlc.play() : player.play() }; return .success }
        center.pauseCommand.addTarget { _ in DispatchQueue.main.async { manuallyPaused = true; useVlc ? vlc.pause() : player.pause() }; return .success }
    }
}

func needsSecondEngine(_ url: String) -> Bool {
    guard let media = URL(string: url) else { return false }
    return ["ts","m2ts","mkv","avi","mpeg","mpg","divx","flv","webm","wmv","ogg","opus","ac3","dts"].contains(media.pathExtension.lowercased()) || ["udp","rtsp","rtmp","rtp"].contains(media.scheme?.lowercased() ?? "")
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let fill: Bool
    var onReady: (PlayerLayerView) -> Void

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        view.backgroundColor = .black
        DispatchQueue.main.async { onReady(view) }
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
        let gravity: AVLayerVideoGravity = fill ? .resizeAspectFill : .resizeAspect
        if view.playerLayer.videoGravity != gravity { view.playerLayer.videoGravity = gravity }
    }

    static func dismantleUIView(_ view: PlayerLayerView, coordinator: ()) {
        view.playerLayer.player = nil
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.activeTintColor = .white
        view.tintColor = .white
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
