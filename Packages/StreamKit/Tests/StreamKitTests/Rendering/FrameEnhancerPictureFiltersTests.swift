//
//  FrameEnhancerPictureFiltersTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/18.
//

import CoreVideo
import Metal
import Testing

@testable import StreamKit

@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a Metal device"))
struct FrameEnhancerPictureFiltersTests {
    @Test
    func filterWhenNothingIsOnThenLeavesTheFrameToTheCaller() throws {
        // Given
        let enhancer = try makeEnhancer()

        // When
        let output = enhancer.filter(try makeFrame(), request: makeRequest())

        // Then
        #expect(output == nil)
        #expect(enhancer.activeEngine == nil)
    }

    @Test
    func filterWhenAFilterIsOnThenKeepsTheSourceSize() throws {
        // Given
        let enhancer = try makeEnhancer()
        var request = makeRequest()
        request.isDeblocking = true

        // When
        let output = try #require(enhancer.filter(try makeFrame(), request: request))

        // Then
        #expect(CVPixelBufferGetWidth(output) == 640)
        #expect(CVPixelBufferGetHeight(output) == 360)
        #expect(enhancer.activeEngine == .metal)
    }

    @Test
    func filterWhenUpscalingThenFillsTheScreen() throws {
        // Given
        let enhancer = try makeEnhancer()

        // When
        let output = try #require(
            enhancer.filter(try makeFrame(), request: makeRequest(isUpscaling: true))
        )

        // Then
        #expect(CVPixelBufferGetWidth(output) == 1280)
        #expect(CVPixelBufferGetHeight(output) == 720)
        #expect(enhancer.activeEngine == (enhancer.supportsUpscaling ? .metalFX : .metal))
    }

    @Test
    func filterWhenMetalFXHasFailedThenUpscalesWithMetal() throws {
        // Given
        let enhancer = try makeEnhancer()
        enhancer.hasMetalFXFailed = true

        // When
        let output = try #require(
            enhancer.filter(try makeFrame(), request: makeRequest(isUpscaling: true))
        )

        // Then
        #expect(CVPixelBufferGetWidth(output) == 1280)
        #expect(enhancer.activeEngine == .metal)
    }

    @Test
    func filterWhenDenoisingThenKeepsHistoryForTheNextFrame() throws {
        // Given
        let enhancer = try makeEnhancer()
        var request = makeRequest()
        request.isDenoising = true

        // When
        let output = enhancer.filter(try makeFrame(), request: request)

        // Then
        #expect(output != nil)
        #expect(enhancer.temporalHistory.take() != nil)
    }
}

private extension FrameEnhancerPictureFiltersTests {
    func makeEnhancer() throws -> FrameEnhancer {
        let device = try #require(MTLCreateSystemDefaultDevice())

        return try #require(FrameEnhancer(metalDevice: device))
    }

    func makeRequest(isUpscaling: Bool = false) -> EnhancementRequest {
        .init(
            isUpscaling: isUpscaling,
            sharpening: 0,
            fit: .fit,
            isToneMappingHDR: false,
            drawableSize: CGSize(width: 1280, height: 720)
        )
    }

    func makeFrame() throws -> CVPixelBuffer {
        let attributes: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var created: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil,
            640,
            360,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            attributes as CFDictionary,
            &created
        )
        try #require(status == kCVReturnSuccess)

        return try #require(created)
    }
}
