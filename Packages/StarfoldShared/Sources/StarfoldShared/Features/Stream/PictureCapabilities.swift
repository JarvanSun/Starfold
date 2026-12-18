//
//  PictureCapabilities.swift
//  StarfoldShared
//
//  Created by Jiawen Sun on 2026/11/12.
//

public struct PictureCapabilities {
    let canFit: Bool
    let canEnhance: Bool
    let isEnhancedByDefault: Bool
    let canGenerateFrames: Bool
    let shouldKeepLastFrame: Bool
    let isHDRDisplayAvailable: (() -> Bool)?

    public init(
        canFit: Bool,
        canEnhance: Bool,
        isEnhancedByDefault: Bool,
        canGenerateFrames: Bool,
        shouldKeepLastFrame: Bool,
        isHDRDisplayAvailable: (() -> Bool)?
    ) {
        self.canFit = canFit
        self.canEnhance = canEnhance
        self.isEnhancedByDefault = isEnhancedByDefault
        self.canGenerateFrames = canGenerateFrames
        self.shouldKeepLastFrame = shouldKeepLastFrame
        self.isHDRDisplayAvailable = isHDRDisplayAvailable
    }
}
