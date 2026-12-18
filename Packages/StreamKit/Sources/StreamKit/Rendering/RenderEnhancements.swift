//
//  RenderEnhancements.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/11/12.
//

public struct RenderEnhancements: Equatable, Sendable {
    var isUpscaling: Bool
    var sharpening: Float
    var fit: PictureFit
    var isToneMappingHDR: Bool
    var isDeblocking: Bool
    var isDebanding: Bool
    var isDenoising: Bool

    var isFiltering: Bool {
        isUpscaling || isDeblocking || isDebanding || isDenoising || sharpening > 0
    }

    public init(
        isUpscaling: Bool,
        sharpening: Float,
        fit: PictureFit,
        isToneMappingHDR: Bool,
        isDeblocking: Bool = false,
        isDebanding: Bool = false,
        isDenoising: Bool = false
    ) {
        self.isUpscaling = isUpscaling
        self.sharpening = sharpening
        self.fit = fit
        self.isToneMappingHDR = isToneMappingHDR
        self.isDeblocking = isDeblocking
        self.isDebanding = isDebanding
        self.isDenoising = isDenoising
    }
}
