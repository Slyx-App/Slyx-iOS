// Copyright (C) 2026 YAi. All rights reserved.
#import <MobileVLCKit/MobileVLCKit.h>
static inline void SlyxTone(VLCMediaPlayer *player, BOOL active, CGFloat low, CGFloat mid, CGFloat high, BOOL clarity) {
    player.equalizerEnabled = active;
    if (!active) return;
    player.preAmplification = -MAX(0, MAX(low, MAX(mid + (clarity ? 3 : 0), high)));
    for (int i = 0; i < 10; ++i) {
        CGFloat gain = i < 3 ? low : (i < 7 ? mid : high);
        if (clarity && (i == 5 || i == 6)) gain += 3;
        [player setAmplification:gain forBand:i];
    }
}

static inline void SlyxConfigureMedia(VLCMediaPlayer *player, NSURL *url, BOOL compress) {
    VLCMedia *media = [[VLCMedia alloc] initWithURL:url];
    if (compress) {
        [media addOption:@":audio-filter=compressor"];
        [media addOption:@":compressor-threshold=-18"];
        [media addOption:@":compressor-ratio=3"];
        [media addOption:@":compressor-makeup-gain=4"];
    }
    player.media = media;
}
