//
//  RenderEnhancements.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/11/12.
//

public struct RenderEnhancements: Equatable, Sendable {
    var cleanBlocks: Bool, deband: Bool, temporal: Bool
    var isUpscaling: Bool
    var sharpening: Float
    var fit: PictureFit
    var isToneMappingHDR: Bool

    public init(
        isUpscaling: Bool,
        sharpening: Float,
        fit: PictureFit,
        isToneMappingHDR: Bool,
        cleanBlocks: Bool = false,
        deband: Bool = false,
        temporal: Bool = false
    ) {
        self.cleanBlocks = cleanBlocks
        self.deband = deband
        self.temporal = temporal
        self.isUpscaling = isUpscaling
        self.sharpening = sharpening
        self.fit = fit
        self.isToneMappingHDR = isToneMappingHDR
    }
}
