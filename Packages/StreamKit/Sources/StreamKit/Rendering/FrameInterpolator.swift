//
//  FrameInterpolator.swift
//  StreamKit
//
//  Created on 2026/12/10.
//

#if os(macOS)
import CoreMedia
import CoreVideo
import Foundation
import Metal
import QuartzCore
import VideoToolbox
import os

final class FrameInterpolator: FrameInterpolating, @unchecked Sendable {
    struct Format: Equatable {
        let width: Int
        let height: Int
        let pixelFormat: OSType

        init?(_ buffer: CVPixelBuffer) {
            width = CVPixelBufferGetWidth(buffer)
            height = CVPixelBufferGetHeight(buffer)
            pixelFormat = CVPixelBufferGetPixelFormatType(buffer)

            guard (width <= 1920 && height <= 1080) || (width <= 1080 && height <= 1920),
                pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                    || pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                CVPixelBufferGetIOSurface(buffer) != nil
            else { return nil }
        }

        var isFullRange: Bool {
            pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        }
    }

    private struct State {
        var format: Format?
        var targetRate: FrameGenerationRate?
        var isReady = false
        var isBusy = false
    }

    private final class Session {
        let targetRate: FrameGenerationRate
        let processor = VTFrameProcessor()
        let sourcePool: CVPixelBufferPool
        let destinationPool: CVPixelBufferPool
        let displayPool: CVPixelBufferPool?
        let transfer: VTPixelTransferSession?
        private var lastInput: (original: CVPixelBuffer, converted: CVPixelBuffer)?

        init?(format: Format, targetRate: FrameGenerationRate) {
            self.targetRate = targetRate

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
                let sourcePool = Self.makePool(configuration.sourcePixelBufferAttributes),
                let destinationPool = Self.makePool(configuration.destinationPixelBufferAttributes)
            else { return nil }

            var transfer: VTPixelTransferSession?
            if format.isFullRange || format.width != width || format.height != height {
                let attributes: [String: Any] = [
                    kCVPixelBufferWidthKey as String: format.width,
                    kCVPixelBufferHeightKey as String: format.height,
                    kCVPixelBufferPixelFormatTypeKey as String: format.pixelFormat,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:],
                ]
                guard let pool = Self.makePool(attributes),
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
            let limits = [kCVPixelBufferPoolAllocationThresholdKey as String: 8] as CFDictionary
            var buffer: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
                nil,
                pool,
                limits,
                &buffer
            )

            return status == kCVReturnSuccess ? buffer : nil
        }

        private static func makePool(_ attributes: [String: Any]) -> CVPixelBufferPool? {
            var attributes = attributes
            attributes[kCVPixelBufferMetalCompatibilityKey as String] = true
            var pool: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)

            return status == kCVReturnSuccess ? pool : nil
        }
    }

    private let metalDevice: MTLDevice
    private let queue = DispatchQueue(label: "StreamKit.interpolate", qos: .userInteractive)
    private let status = OSAllocatedUnfairLock(initialState: State())

    // Accessed only on the worker queue.
    private var session: Session?
    private var enhancer: FrameEnhancer?

    init(metalDevice: MTLDevice) {
        self.metalDevice = metalDevice
    }

    func prepare(_ format: Format, targetRate: FrameGenerationRate) -> Bool {
        let shouldStart = status.withLock { state in
            guard !state.isBusy, state.format != format || state.targetRate != targetRate
            else { return false }

            state = State(format: format, targetRate: targetRate, isBusy: true)
            return true
        }
        if shouldStart {
            queue.async { [self] in
                session = nil
                session = Session(format: format, targetRate: targetRate)
                status.withLock {
                    $0.isReady = session != nil
                    $0.isBusy = false
                }
            }
        }

        return status.withLock {
            $0.format == format && $0.targetRate == targetRate && $0.isReady
        }
    }

    func generate(
        previous: DecodedFrame,
        current: DecodedFrame,
        enhancement: EnhancementRequest?,
        deadline: CFTimeInterval
    ) -> LastFrame? {
        guard CACurrentMediaTime() < deadline,
            let format = Format(current.pixelBuffer),
            status.withLock({ state in
                guard state.format == format, state.isReady, !state.isBusy else { return false }

                state.isBusy = true
                return true
            })
        else { return nil }

        let result = OSAllocatedUnfairLock<LastFrame?>(initialState: nil)
        let finished = DispatchSemaphore(value: 0)
        queue.async { [self] in
            guard CACurrentMediaTime() < deadline else {
                status.withLock { $0.isBusy = false }
                finished.signal()

                return
            }

            interpolate(previous: previous, current: current) { [self] frame in
                defer {
                    status.withLock { $0.isBusy = false }
                    finished.signal()
                }
                guard let frame, let session, CACurrentMediaTime() < deadline else { return }

                let usesLowResolutionEnhancement =
                    enhancement != nil && session.targetRate == .oneHundredTwentyFPS
                let displayInput =
                    usesLowResolutionEnhancement
                    ? frame.pixelBuffer
                    : session.output(frame.pixelBuffer, matching: current.pixelBuffer)
                guard let displayInput, CACurrentMediaTime() < deadline else { return }

                let output: CVPixelBuffer
                if let enhancement {
                    if enhancer == nil { enhancer = FrameEnhancer(metalDevice: metalDevice) }
                    guard
                        let enhanced = enhancer?.enhance(
                            displayInput,
                            request: enhancement,
                            sourceSize: usesLowResolutionEnhancement
                                ? CGSize(width: format.width, height: format.height) : nil
                        )
                    else {
                        return
                    }

                    output = enhanced
                } else {
                    output = displayInput
                }

                result.withLock { $0 = LastFrame(pixelBuffer: output) }
            }
        }

        // Only the render queue waits, and it can always submit the real frame on its own.
        guard finished.wait(timeout: .now() + max(0, deadline - CACurrentMediaTime())) == .success,
            CACurrentMediaTime() < deadline
        else { return nil }

        return result.withLock { $0 }
    }

    private func interpolate(
        previous: DecodedFrame,
        current: DecodedFrame,
        completion: @escaping @Sendable (LastFrame?) -> Void
    ) {
        let ticks = current.timing.rtpTimestamp &- previous.timing.rtpTimestamp
        let currentTime = CMTime(seconds: current.timing.arrival, preferredTimescale: 90_000)
        let previousTime = currentTime - CMTime(value: Int64(ticks), timescale: 90_000)
        let midpointTime = currentTime - CMTime(value: Int64(ticks), timescale: 180_000)

        guard let session,
            let inputs = session.inputs(
                previous: previous.pixelBuffer,
                current: current.pixelBuffer
            ),
            let output = session.makeBuffer(in: session.destinationPool),
            let source = VTFrameProcessorFrame(
                buffer: inputs.current,
                presentationTimeStamp: currentTime
            ),
            let past = VTFrameProcessorFrame(
                buffer: inputs.previous,
                presentationTimeStamp: previousTime
            ),
            let midpoint = VTFrameProcessorFrame(
                buffer: output,
                presentationTimeStamp: midpointTime
            ),
            let parameters = VTLowLatencyFrameInterpolationParameters(
                sourceFrame: source,
                previousFrame: past,
                interpolationPhase: [0.5],
                destinationFrames: [midpoint]
            )
        else {
            completion(nil)

            return
        }

        CVBufferPropagateAttachments(inputs.current, output)
        let destination = LastFrame(pixelBuffer: output)
        session.processor.process(parameters: parameters) { [queue] _, error in
            queue.async {
                completion(error == nil ? destination : nil)
            }
        }
    }
}
#endif
