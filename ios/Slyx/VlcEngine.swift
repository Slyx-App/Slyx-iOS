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
        #endif
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
