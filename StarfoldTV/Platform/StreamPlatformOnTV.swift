//
//  StreamPlatformOnTV.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StarfoldShared
import StreamKit

extension StreamPlatform {
    init() {
        self.init(
            controllerRouting: .gated,
            pictureCapabilities: .init(
                canFit: true,
                canEnhance: true,
                isEnhancedByDefault: false,
                canGenerateFrames: false,
                shouldKeepLastFrame: false,
                isHDRDisplayAvailable: nil
            ),
            overlays: .init(
                statisticsRows: [.resolution, .upscaled, .frameRate, .bitrate, .codec, .lowered],
                controlsHideDelay: nil
            ),
            touchPlatform: nil
        )
    }
}
