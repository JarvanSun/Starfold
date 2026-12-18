//
//  StreamPlatformOnMac.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StarfoldShared
import StreamKit
import VideoToolbox

extension StreamPlatform {
    init() {
        self.init(
            controllerRouting: .direct,
            pictureCapabilities: .init(
                canFit: true,
                canEnhance: true,
                isEnhancedByDefault: true,
                canGenerateFrames: VTLowLatencyFrameInterpolationConfiguration.isSupported,
                shouldKeepLastFrame: true,
                isHDRDisplayAvailable: { HDRDisplay().isAvailable }
            ),
            overlays: .init(
                statisticsRows: [
                    .resolution,
                    .codec,
                    .upscaled,
                    .dynamicRange,
                    .lowered,
                    .frameRate,
                    .generatedFrames,
                    .bitrate,
                    .network,
                    .roundTrip,
                    .decode,
                    .jitterBuffer,
                    .display,
                    .packetLoss,
                ],
                controlsHideDelay: .seconds(3)
            ),
            touchPlatform: nil
        )
    }
}
