//
//  FrameInterpolatorTests.swift
//  StreamKitTests
//
//  Created on 2026/12/10.
//

#if os(macOS)
import CoreMedia
import CoreVideo
import Foundation
import Metal
import QuartzCore
import Testing
import VideoToolbox

@testable import StreamKit

struct FrameInterpolatorTests {
    @Test(
        .enabled(
            if: VTLowLatencyFrameInterpolationConfiguration.isSupported,
            "needs VideoToolbox frame interpolation"
        ),
        arguments: [
            (
                1280, 720, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                FrameGenerationRate.sixtyFPS
            ),
            (1280, 720, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, .sixtyFPS),
            (1920, 1080, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, .sixtyFPS),
            (1920, 1080, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, .oneHundredTwentyFPS),
            (2560, 1440, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, .sixtyFPS),
            (2560, 1440, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, .sixtyFPS),
            (2560, 1440, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, .oneHundredTwentyFPS),
        ]
    )
    func generateWhenHardwareSupportsInterpolationThenPreservesInputFormat(
        width: Int,
        height: Int,
        pixelFormat: OSType,
        targetRate: FrameGenerationRate
    ) async throws {
        // Given
        let device = try #require(MTLCreateSystemDefaultDevice())
        let interpolator = FrameInterpolator(metalDevice: device)
        let highRefresh = targetRate == .oneHundredTwentyFPS
        let previous = try makeFrame(
            width: width,
            height: height,
            pixelFormat: pixelFormat,
            rtp: 0,
            barX: 180
        )
        let current = try makeFrame(
            width: width,
            height: height,
            pixelFormat: pixelFormat,
            rtp: highRefresh ? 1_500 : 3_000,
            barX: 210
        )
        let format = try #require(FrameInterpolator.Format(current.pixelBuffer))

        let hardwareWarmUpAllowance: CFTimeInterval = 10
        let isReady = await Eventually(timeout: .seconds(hardwareWarmUpAllowance)).holds {
            interpolator.prepare(format, targetRate: targetRate)
        }
        try #require(isReady)

        // When
        #expect(
            interpolator.generate(
                previous: previous,
                current: current,
                enhancement: nil,
                deadline: CACurrentMediaTime() - 1
            ) == nil
        )

        let frame = try #require(
            interpolator.generate(
                previous: previous,
                current: current,
                enhancement: nil,
                deadline: CACurrentMediaTime() + hardwareWarmUpAllowance
            )
        )

        let output = frame.pixelBuffer

        // Then
        #expect(CVPixelBufferGetPixelFormatType(output) == pixelFormat)
        #expect(CVPixelBufferGetWidth(output) == width)
        #expect(CVPixelBufferGetHeight(output) == height)
        #expect(
            CVBufferCopyAttachment(output, kCVImageBufferYCbCrMatrixKey, nil) as? String
                == kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String
        )
        try expectMatchingFormat(output, source: current.pixelBuffer)
        let black = pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ? 0 : 16
        #expect(abs(Int(try luma(output, x: 20, y: 20)) - black) <= 3)
        #expect(try luma(output, x: 300, y: 300) > 150)

        let enhancer = try #require(FrameEnhancer(metalDevice: device))
        let next = try makeFrame(
            width: width,
            height: height,
            pixelFormat: pixelFormat,
            rtp: highRefresh ? 3_000 : 6_000,
            barX: 240
        )
        let request = EnhancementRequest(
            isUpscaling: highRefresh && enhancer.supportsUpscaling,
            sharpening: 0.3,
            fit: .fit,
            isToneMappingHDR: false,
            drawableSize: CGSize(width: 2560, height: 1440)
        )
        let enhancedSource = try #require(enhancer.enhance(next.pixelBuffer, request: request))
        let enhancedOutput = try #require(
            interpolator.generate(
                previous: current,
                current: next,
                enhancement: request,
                deadline: CACurrentMediaTime() + hardwareWarmUpAllowance
            )
        )
        try expectMatchingFormat(enhancedOutput.pixelBuffer, source: enhancedSource)
    }

    @Test(
        .enabled(
            if: VTLowLatencyFrameInterpolationConfiguration.isSupported,
            "needs VideoToolbox frame interpolation"
        )
    )
    func releaseThenTheNextPrepareBuildsAWorkingSessionAgain() async throws {
        // Given
        let device = try #require(MTLCreateSystemDefaultDevice())
        let interpolator = FrameInterpolator(metalDevice: device)
        let pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let previous = try makeFrame(
            width: 1280,
            height: 720,
            pixelFormat: pixelFormat,
            rtp: 0,
            barX: 180
        )
        let current = try makeFrame(
            width: 1280,
            height: 720,
            pixelFormat: pixelFormat,
            rtp: 3_000,
            barX: 210
        )
        let format = try #require(FrameInterpolator.Format(current.pixelBuffer))
        let hardwareWarmUpAllowance: CFTimeInterval = 10
        let ready = Eventually(timeout: .seconds(hardwareWarmUpAllowance))
        try #require(await ready.holds { interpolator.prepare(format, targetRate: .sixtyFPS) })
        let first = interpolator.generate(
            previous: previous,
            current: current,
            enhancement: nil,
            deadline: CACurrentMediaTime() + hardwareWarmUpAllowance
        )

        // When
        interpolator.release()
        let afterRelease = interpolator.generate(
            previous: previous,
            current: current,
            enhancement: nil,
            deadline: CACurrentMediaTime() + hardwareWarmUpAllowance
        )
        try #require(await ready.holds { interpolator.prepare(format, targetRate: .sixtyFPS) })
        let second = interpolator.generate(
            previous: previous,
            current: current,
            enhancement: nil,
            deadline: CACurrentMediaTime() + hardwareWarmUpAllowance
        )

        // Then
        #expect(first != nil)
        #expect(afterRelease == nil)
        #expect(second != nil)
    }

    @Test
    func formatWhenResolutionOrPixelFormatIsUnsupportedThenRejectsTheBuffer() throws {
        // Given
        let large = try makeBuffer(
            width: 3840,
            height: 2160,
            pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        )
        let rgb = try makeBuffer(width: 1280, height: 720, pixelFormat: kCVPixelFormatType_32BGRA)
        let tenBit = try makeBuffer(
            width: 2560,
            height: 1440,
            pixelFormat: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        )

        // When / Then
        #expect(FrameInterpolator.Format(large) == nil)
        #expect(FrameInterpolator.Format(rgb) == nil)
        #expect(FrameInterpolator.Format(tenBit) == nil)
    }
}

private extension FrameInterpolatorTests {
    func expectMatchingFormat(_ output: CVPixelBuffer, source: CVPixelBuffer) throws {
        var description: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: nil,
            imageBuffer: source,
            formatDescriptionOut: &description
        )
        try #require(status == noErr)
        let sourceFormat = try #require(description)

        #expect(CMVideoFormatDescriptionMatchesImageBuffer(sourceFormat, imageBuffer: output))
    }

    func makeFrame(
        width: Int,
        height: Int,
        pixelFormat: OSType,
        rtp: UInt32,
        barX: Int
    ) throws -> DecodedFrame {
        let buffer = try makeBuffer(width: width, height: height, pixelFormat: pixelFormat)
        let fullRange = pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        try #require(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let y = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
        let uv = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 1))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        y.initializeMemory(as: UInt8.self, repeating: fullRange ? 0 : 16, count: stride * height)
        uv.initializeMemory(
            as: UInt8.self,
            repeating: 128,
            count: CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * (height / 2)
        )
        for row in 260..<450 {
            (y + row * stride + barX).initializeMemory(
                as: UInt8.self,
                repeating: fullRange ? 255 : 235,
                count: 200
            )
        }
        CVBufferSetAttachment(
            buffer,
            kCVImageBufferYCbCrMatrixKey,
            kCVImageBufferYCbCrMatrix_ITU_R_709_2,
            .shouldPropagate
        )
        CVBufferSetAttachment(
            buffer,
            kCVImageBufferColorPrimariesKey,
            kCVImageBufferColorPrimaries_ITU_R_709_2,
            .shouldPropagate
        )
        CVBufferSetAttachment(
            buffer,
            kCVImageBufferTransferFunctionKey,
            kCVImageBufferTransferFunction_ITU_R_709_2,
            .shouldPropagate
        )
        CVBufferSetAttachment(
            buffer,
            kCVImageBufferChromaLocationTopFieldKey,
            kCVImageBufferChromaLocation_Center,
            .shouldPropagate
        )
        let aperture =
            [
                kCVImageBufferCleanApertureWidthKey as String: width - 4,
                kCVImageBufferCleanApertureHeightKey as String: height - 4,
                kCVImageBufferCleanApertureHorizontalOffsetKey as String: 0,
                kCVImageBufferCleanApertureVerticalOffsetKey as String: 0,
            ] as CFDictionary
        CVBufferSetAttachment(buffer, kCVImageBufferCleanApertureKey, aperture, .shouldPropagate)

        return DecodedFrame(
            pixelBuffer: buffer,
            timing: DecodedFrameTiming(rtpTimestamp: rtp, arrival: CACurrentMediaTime())
        )
    }

    func makeBuffer(width: Int, height: Int, pixelFormat: OSType) throws -> CVPixelBuffer {
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
        var buffer: CVPixelBuffer?
        try #require(
            CVPixelBufferCreate(nil, width, height, pixelFormat, attributes, &buffer)
                == kCVReturnSuccess
        )

        return try #require(buffer)
    }

    func luma(_ buffer: CVPixelBuffer, x: Int, y: Int) throws -> UInt8 {
        try #require(CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let address = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)

        return address.load(fromByteOffset: y * stride + x, as: UInt8.self)
    }
}
#endif
