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

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: player, fill: aspect == "fill")
                .ignoresSafeArea()
                .gesture(DragGesture().onEnded { value in
                    guard !locked, isLive else { return }
                    if value.translation.width < -40 { zap(1) }
                    if value.translation.width > 40 { zap(-1) }
                })
                .onTapGesture { if !locked { overlay.toggle() } }
            if overlay && !locked { overlayBody }
            if locked {
                VStack {
                    Spacer()
                    Button(store.t("lock")) { locked = false }
                        .padding()
                        .accessibilityIdentifier("player-unlock")
                }
            }
        }
        .onAppear { start() }
        .onDisappear { player.pause() }
        .statusBarHidden(true)
    }

    private var overlayBody: some View {
        VStack {
            HStack {
                Button(store.t("cancel")) { dismiss() }.accessibilityIdentifier("player-close")
                Text(title).foregroundStyle(.white).lineLimit(1)
                Spacer()
                Text(engineName).font(.caption).foregroundStyle(.white.opacity(0.8))
            }
            .padding()
            Spacer()
            if !status.isEmpty {
                Text(status).foregroundStyle(.white)
                Button(store.t("retry")) { start() }.accessibilityIdentifier("player-retry")
            }
            HStack(spacing: 18) {
                Button(store.t("audio")) { cycleAudio() }.accessibilityIdentifier("player-audio")
                Button(store.t("subs")) { cycleSubs() }.accessibilityIdentifier("player-subs")
                Button(store.t("aspect")) { aspect = aspect == "fit" ? "fill" : "fit" }.accessibilityIdentifier("player-aspect")
                Button(store.t("lock")) { locked = true }.accessibilityIdentifier("player-lock")
                Button(store.t("sleep")) { armSleep() }.accessibilityIdentifier("player-sleep")
                AirPlayButton().frame(width: 36, height: 36).accessibilityIdentifier("player-airplay")
            }
            .foregroundStyle(.white)
            .padding()
            .background(.black.opacity(0.45))
        }
    }

    private var engineName: String {
        needsSecondEngine(url) ? "AVPlayer → запасной движок" : "AVPlayer"
    }

    private func start() {
        status = ""
        guard let media = URL(string: url) else { status = "Нет ссылки на поток"; return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: media)
        player.replaceCurrentItem(with: item)
        player.play()
        publishNowPlaying()
        observe(item)
    }

    private func observe(_ item: AVPlayerItem) {
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if item.status == .failed || player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                if retries < 2 {
                    retries += 1
                    start()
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

struct VideoSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    let fill: Bool

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.showsPlaybackControls = false
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        vc.player = player
        vc.videoGravity = fill ? .resizeAspectFill : .resizeAspect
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
