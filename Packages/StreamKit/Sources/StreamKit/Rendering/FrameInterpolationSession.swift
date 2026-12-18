//
//  FrameInterpolationSession.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/12/19.
//

#if os(macOS)
import CoreVideo
import VideoToolbox

final class FrameInterpolationSession {
    let processor = VTFrameProcessor()
    let sourcePool: CVPixelBufferPool
    let destinationPool: CVPixelBufferPool
    let displayPool: CVPixelBufferPool?
    let transfer: VTPixelTransferSession?
    private var lastInput: (original: CVPixelBuffer, converted: CVPixelBuffer)?

    init?(format: FrameInterpolator.Format, targetRate: FrameGenerationRate) {
        func makePool(_ attributes: [String: Any]) -> CVPixelBufferPool? {
            var attributes = attributes
            attributes[kCVPixelBufferMetalCompatibilityKey as String] = true
            var pool: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)

            return status == kCVReturnSuccess ? pool : nil
        }

        let sizeLimit = targetRate.processingSizeLimit
        let scale = min(
            1,
            sizeLimit.width / Double(format.width),
            sizeLimit.height / Double(format.height)
        )
        let width = Int((Double(format.width) * scale).rounded()) & ~1
        let height = Int((Double(format.height) * scale).rounded()) & ~1
        if #available(macOS 27.0, *) {
            guard
                let maximumDimension =
                    VTLowLatencyFrameInterpolationConfiguration
                    .maximumDimension(forSpatialScaleFactor: 1),
                let maximumPixelCount =
                    VTLowLatencyFrameInterpolationConfiguration
                    .maximumPixelCount(forSpatialScaleFactor: 1),
                max(width, height) <= maximumDimension,
                width * height <= maximumPixelCount
            else { return nil }
        }

        let videoRange = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        guard
            let configuration = VTLowLatencyFrameInterpolationConfiguration(
                frameWidth: width,
                frameHeight: height,
                numberOfInterpolatedFrames: 1
            ), configuration.supportedPixelFormats.contains(videoRange),
            let sourcePool = makePool(configuration.sourcePixelBufferAttributes),
            let destinationPool = makePool(configuration.destinationPixelBufferAttributes)
        else { return nil }

        var transfer: VTPixelTransferSession?
        if format.isFullRange || format.width != width || format.height != height {
            let attributes: [String: Any] = [
                kCVPixelBufferWidthKey as String: format.width,
                kCVPixelBufferHeightKey as String: format.height,
                kCVPixelBufferPixelFormatTypeKey as String: format.pixelFormat,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            ]
            guard let pool = makePool(attributes),
                VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer)
                    == noErr
            else { return nil }

            displayPool = pool
        } else {
            displayPool = nil
        }

        self.sourcePool = sourcePool
        self.destinationPool = destinationPool
        self.transfer = transfer
        do {
            try processor.startSession(configuration: configuration)
        } catch {
            return nil
        }
    }

    deinit {
        processor.endSession()
        if let transfer {
            VTPixelTransferSessionInvalidate(transfer)
        }
    }

    func inputs(
        previous: CVPixelBuffer,
        current: CVPixelBuffer
    ) -> (previous: CVPixelBuffer, current: CVPixelBuffer)? {
        guard transfer != nil else { return (previous, current) }

        let reference =
            lastInput.flatMap { $0.original === previous ? $0.converted : nil }
            ?? converted(previous, pool: sourcePool)
        guard let reference, let input = converted(current, pool: sourcePool) else {
            return nil
        }

        lastInput = (current, input)
        return (reference, input)
    }

    func output(_ buffer: CVPixelBuffer, matching source: CVPixelBuffer) -> CVPixelBuffer? {
        guard let displayPool else { return buffer }
        guard let result = converted(buffer, pool: displayPool) else { return nil }

        let key = kCVImageBufferCleanApertureKey
        var mode = CVAttachmentMode.shouldPropagate
        if let aperture = CVBufferCopyAttachment(source, key, &mode) {
            CVBufferSetAttachment(result, key, aperture, mode)
        } else {
            CVBufferRemoveAttachment(result, key)
        }

        return result
    }

    private func converted(_ buffer: CVPixelBuffer, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        guard let transfer, let result = makeBuffer(in: pool),
            VTPixelTransferSessionTransferImage(transfer, from: buffer, to: result) == noErr
        else { return nil }

        return result
    }

    func makeBuffer(in pool: CVPixelBufferPool) -> CVPixelBuffer? {
        let maximumBuffers = 8
        let limits =
            [kCVPixelBufferPoolAllocationThresholdKey as String: maximumBuffers] as CFDictionary
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
            nil,
            pool,
            limits,
            &buffer
        )

        return status == kCVReturnSuccess ? buffer : nil
    }
}
#endif
