// Copyright (C) 2026 YAi. All rights reserved.
#import <MobileVLCKit/MobileVLCKit.h>
static inline void SlyxTone(VLCMediaPlayer *player, BOOL active, const double *bands) {
    player.equalizerEnabled = active;
    if (!active || !bands) return;
    player.preAmplification = bands[0];
    for (int i = 0; i < 10; ++i) [player setAmplification:bands[i + 1] forBand:i];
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
