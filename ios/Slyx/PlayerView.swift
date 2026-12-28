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
    @State private var ticking = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                if useVlc {
                    VlcSurface(url: url, box: vlc)
                } else {
                    PlayerLayerSurface(player: player, fill: aspect == "fill") { view in
                        layerView = view
                        if AVPictureInPictureController.isPictureInPictureSupported() {
                            pip = AVPictureInPictureController(playerLayer: view.playerLayer)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .gesture(DragGesture().onEnded { value in
                guard !locked, isLive else { return }
                if value.translation.width < -40 { zap(1) }
                if value.translation.width > 40 { zap(-1) }
            })
            .onTapGesture { if !locked { overlay.toggle() } }
            if locked {
                VStack {
                    Spacer()
                    Button(store.t("lock")) { locked = false }
                        .padding()
                        .accessibilityIdentifier("player-unlock")
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if overlay && !locked { headerBar }
        }
        .safeAreaInset(edge: .bottom) {
            if overlay && !locked { controlBar }
        }
        .onAppear { start(); tick() }
        .onDisappear { ticking = false; player.pause(); vlc.stop() }
        .statusBarHidden(true)
    }

    private var headerBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.title3.bold())
            }
            .accessibilityIdentifier("player-close")
            .accessibilityLabel(store.t("cancel"))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                Text(engineName).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            if isLive {
                Text("Live").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.red).clipShape(Capsule())
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.55))
    }

    private var controlBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !status.isEmpty {
                Text(status).foregroundStyle(.white)
                Button(store.t("retry")) { start() }.accessibilityIdentifier("player-retry")
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundStyle(Color(red: 0.36, green: 0.83, blue: 0.65))
                    Text(title).font(.title3.bold()).foregroundStyle(.white).lineLimit(1)
                    Text(clock).font(.caption2).foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                if isLive {
                    Text("Live").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.red).clipShape(Capsule())
                }
            }
            ProgressView(value: progress)
                .tint(Color(red: 0.13, green: 0.47, blue: 1))
                .accessibilityIdentifier("player-progress")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    control("play.fill", "player-play") { togglePlay() }
                    control("backward.end.fill", "player-prev") { zap(-1) }
                    control("forward.end.fill", "player-next") { zap(1) }
                    control("list.bullet", "player-audio") { cycleAudio() }
                    control("heart", "player-fav") {
                        if let channel = store.playing { store.toggleFavorite(channel) }
                    }
                    control("captions.bubble", "player-subs") { cycleSubs() }
                    control("aspectratio", "player-aspect") { aspect = aspect == "fit" ? "fill" : "fit" }
                    control("lock", "player-lock") { locked = true }
                    control("moon", "player-sleep") { armSleep() }
                    control("pip", "player-pip") { pip?.startPictureInPicture() }
                    AirPlayButton().frame(width: 42, height: 42).accessibilityIdentifier("player-airplay")
                }
                .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 18)
        .padding(.top, 10)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom))
    }

    private func control(_ icon: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.white.opacity(0.14)))
        }
        .accessibilityIdentifier(id)
    }

    private var engineName: String {
        useVlc ? "VLC" : "AVPlayer"
    }

    private func start() {
        status = ""
        guard let media = URL(string: url) else { status = "Нет ссылки на поток"; return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if needsSecondEngine(url) && VlcEngine.available {
            useVlc = true
            player.pause()
            publishNowPlaying()
            return
        }
        useVlc = false
        vlc.stop()
        let item = AVPlayerItem(url: media)
        player.replaceCurrentItem(with: item)
        player.play()
        publishNowPlaying()
        observe(item)
    }

    private func togglePlay() {
        if useVlc { vlc.toggle(); return }
        if player.rate == 0 { player.play() } else { player.pause() }
    }

    private func tick() {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        clock = formatter.string(from: Date())
        if let item = player.currentItem, item.duration.seconds.isFinite, item.duration.seconds > 0 {
            progress = min(1, max(0, player.currentTime().seconds / item.duration.seconds))
        } else if isLive {
            progress = 0.7
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if ticking { tick() }
        }
    }

    private func observe(_ item: AVPlayerItem) {
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if item.status == .failed || player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                if retries < 2 {
                    retries += 1
                    start()
                } else if VlcEngine.available {
                    useVlc = true
                    player.pause()
                    status = ""
                } else {
                    status = item.error?.localizedDescription ?? "Поток не открылся"
                }
            }
        }
    }

    private func zap(_ delta: Int) {
        let list = store.visibleChannels()
        guard let current = store.playing, let idx = list.firstIndex(of: current), !list.isEmpty else { return }
        let next = list[(idx + delta + list.count) % list.count]
        store.playing = next
        store.remember(next)
    }

    private func cycleAudio() {
        if useVlc { vlc.cycleAudio(); return }
        guard let item = player.currentItem, let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) else { return }
        let current = item.currentMediaSelection.selectedMediaOption(in: group)
        let options = group.options
        guard let current, let i = options.firstIndex(of: current) else {
            if let first = options.first { item.select(first, in: group) }
            return
        }
        item.select(options[(i + 1) % options.count], in: group)
    }

    private func cycleSubs() {
        if useVlc { vlc.cycleSubs(); return }
        guard let item = player.currentItem, let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) else { return }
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
        guard sleepMinutes > 0 else { return }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(sleepMinutes) * 60 * 1_000_000_000)
            player.pause()
        }
    }

    private func publishNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
        ]
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in player.play(); return .success }
        center.pauseCommand.addTarget { _ in player.pause(); return .success }
    }
}

func needsSecondEngine(_ url: String) -> Bool {
    let lower = url.lowercased()
    return lower.contains(".ts") || lower.contains(".mkv") || lower.contains(".avi") || lower.hasSuffix(".mpeg")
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
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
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
