// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI
import UIKit

#if canImport(MobileVLCKit)
import MobileVLCKit
#endif

enum VlcEngine {
    static var available: Bool {
        #if canImport(MobileVLCKit)
        true
        #else
        false
        #endif
    }
}

final class VlcBox {
    #if canImport(MobileVLCKit)
    var player: VLCMediaPlayer?
    #endif

    var elapsed: Double {
        #if canImport(MobileVLCKit)
        if let player { return Double(player.time.intValue) / 1000 }
        #endif
        return 0
    }

    var videoReady: Bool {
        #if canImport(MobileVLCKit)
        if let player { return player.isPlaying && player.videoSize.width > 0 && elapsed > 0.4 }
        #endif
        return false
    }

    func applyTone() {
        #if canImport(MobileVLCKit)
        guard let player else { return }
        let d = UserDefaults.standard
        SlyxTone(player, d.bool(forKey: "eq"), CGFloat(d.double(forKey: "low")), CGFloat(d.double(forKey: "mid")), CGFloat(d.double(forKey: "high")), d.bool(forKey: "clarity"))
        #endif
    }

    func seek(_ seconds: Double) {
        #if canImport(MobileVLCKit)
        guard seconds > 0, seconds < 2147483 else { return }
        player?.time = VLCTime(int: Int32(seconds * 1000))
        #endif
    }

    func play() {
        #if canImport(MobileVLCKit)
        player?.play()
        #endif
    }

    func pause() {
        #if canImport(MobileVLCKit)
        player?.pause()
        #endif
    }

    func toggle() {
        #if canImport(MobileVLCKit)
        guard let player else { return }
        if player.isPlaying { player.pause() } else { player.play() }
        #endif
    }

    func stop() {
        #if canImport(MobileVLCKit)
        player?.stop()
        #endif
    }

    func cycleAudio() {
        #if canImport(MobileVLCKit)
        guard let player else { return }
        let indexes = player.audioTrackIndexes.compactMap { ($0 as? NSNumber)?.intValue }
        guard !indexes.isEmpty else { return }
        let current = Int(player.currentAudioTrackIndex)
        let next = indexes.firstIndex(of: current).map { indexes[($0 + 1) % indexes.count] } ?? indexes[0]
        player.currentAudioTrackIndex = Int32(next)
        #endif
    }

    func cycleSubs() {
        #if canImport(MobileVLCKit)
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
        #endif
    }
}

struct VlcSurface: UIViewRepresentable {
    let url: String
    let box: VlcBox

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        #if canImport(MobileVLCKit)
        let player = VLCMediaPlayer()
        player.drawable = view
        if let mediaURL = URL(string: url) {
            player.media = VLCMedia(url: mediaURL)
        }
        player.play()
        box.player = player
        box.applyTone()
        #endif
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
