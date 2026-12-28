// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UIKit

import MobileVLCKit

enum VlcEngine {
    static var available: Bool {
        true
    }
}

final class VlcBox {
    var player: VLCMediaPlayer?

    var elapsed: Double {
        if let player { return Double(player.time.intValue) / 1000 }
        return 0
    }

    var videoReady: Bool {
        if let player { return player.isPlaying && player.videoSize.width > 0 && elapsed > 0.4 }
        return false
    }

    var duration: Double {
        guard let media = player?.media else { return 0 }
        return max(0, Double(media.length.intValue) / 1000)
    }
    var ended: Bool { player?.state == .ended }
    var running: Bool { player?.isPlaying == true }
    var audioName: String? {
        guard let player, let names = player.audioTrackNames as? [String],
              let ids = player.audioTrackIndexes as? [NSNumber],
              let i = ids.firstIndex(where: { $0.int32Value == player.currentAudioTrackIndex }), names.indices.contains(i) else { return nil }
        return names[i]
    }
    var subtitleName: String? {
        guard let player, let names = player.videoSubTitlesNames as? [String],
              let ids = player.videoSubTitlesIndexes as? [NSNumber],
              let i = ids.firstIndex(where: { $0.int32Value == player.currentVideoSubTitleIndex }), names.indices.contains(i) else { return nil }
        return names[i]
    }

    var compression = false
    var videoSize: CGSize { player?.videoSize ?? .zero }

    func applyTone() {
        guard let player else { return }
        let d = UserDefaults.standard
        SlyxTone(player, d.bool(forKey: "eq"), CGFloat(d.double(forKey: "low")), CGFloat(d.double(forKey: "mid")), CGFloat(d.double(forKey: "high")), d.bool(forKey: "clarity"))
    }

    func seek(_ seconds: Double) {
        guard seconds >= 0, seconds < 2147483 else { return }
        player?.time = VLCTime(int: Int32(seconds * 1000))
    }

    func play() {
        player?.play()
    }

    func pause() {
        player?.pause()
    }

    func toggle() {
        guard let player else { return }
        if player.isPlaying { player.pause() } else { player.play() }
    }

    func stop() {
        player?.stop()
    }

    func cycleAudio() {
        guard let player else { return }
        let indexes = player.audioTrackIndexes.compactMap { ($0 as? NSNumber)?.intValue }
        guard !indexes.isEmpty else { return }
        let current = Int(player.currentAudioTrackIndex)
        let next = indexes.firstIndex(of: current).map { indexes[($0 + 1) % indexes.count] } ?? indexes[0]
        player.currentAudioTrackIndex = Int32(next)
    }

    func cycleSubs() {
        guard let player else { return }
        let indexes = player.videoSubTitlesIndexes.compactMap { ($0 as? NSNumber)?.intValue }
        guard !indexes.isEmpty else { return }
        let current = Int(player.currentVideoSubTitleIndex)
        if let i = indexes.firstIndex(of: current), i + 1 < indexes.count {
            player.currentVideoSubTitleIndex = Int32(indexes[i + 1])
        } else if current >= 0 {
            player.currentVideoSubTitleIndex = -1
        } else {
            player.currentVideoSubTitleIndex = Int32(indexes[0])
        }
    }
}

struct VlcSurface: UIViewRepresentable {
    let url: String
    let box: VlcBox

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        let player = VLCMediaPlayer()
        player.drawable = view
        if let mediaURL = URL(string: url) {
            let prefs = UserDefaults.standard
            box.compression = prefs.bool(forKey: "eq") && prefs.bool(forKey: "compressor")
            SlyxConfigureMedia(player, mediaURL, box.compression)
        }
        box.player = player
        player.play()
        box.applyTone()
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
