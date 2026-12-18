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

            let maximumLongSide = 2560
            let maximumShortSide = 1440

            guard max(width, height) <= maximumLongSide, min(width, height) <= maximumShortSide,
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
        var isReleasePending = false
    }

    private let metalDevice: MTLDevice
    private let queue = DispatchQueue(label: "StreamKit.interpolate", qos: .userInteractive)
    private let status = OSAllocatedUnfairLock(initialState: State())

    private var session: FrameInterpolationSession?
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
                session = FrameInterpolationSession(format: format, targetRate: targetRate)
                status.withLock { $0.isReady = session != nil }
                finishWork()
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
                finishWork()
                finished.signal()

                return
            }

            interpolate(previous: previous, current: current) { [self] frame in
                defer {
                    finishWork()
                    finished.signal()
                }
                guard let frame, let session, CACurrentMediaTime() < deadline else { return }

                let output: CVPixelBuffer
                if let enhancement {
                    if enhancer == nil { enhancer = FrameEnhancer(metalDevice: metalDevice) }
                    guard
                        let enhanced = enhancer?.enhance(
                            frame.pixelBuffer,
                            request: enhancement,
                            sourceSize: CGSize(width: format.width, height: format.height)
                        )
                    else {
                        return
                    }

                    output = enhanced
                } else {
                    guard
                        let restored = session.output(
                            frame.pixelBuffer,
                            matching: current.pixelBuffer
                        )
                    else { return }

                    output = restored
                }

                result.withLock { $0 = LastFrame(pixelBuffer: output) }
            }
        }

        guard finished.wait(timeout: .now() + max(0, deadline - CACurrentMediaTime())) == .success,
            CACurrentMediaTime() < deadline
        else { return nil }

        return result.withLock { $0 }
    }

    func release() {
        let isIdle = status.withLock { state in
            let isBusy = state.isBusy
            state = State(isBusy: isBusy, isReleasePending: isBusy)

            return !isBusy
        }
        guard isIdle else { return }

        queue.async { [self] in
            let isStillIdle = status.withLock { $0.format == nil && !$0.isBusy }
            guard isStillIdle else { return }

            session = nil
            enhancer = nil
        }
    }

    private func finishWork() {
        let shouldRelease = status.withLock { state in
            defer { state.isReleasePending = false }

            state.isBusy = false

            return state.isReleasePending
        }
        guard shouldRelease else { return }

        session = nil
        enhancer = nil
    }

    private func interpolate(
        previous: DecodedFrame,
        current: DecodedFrame,
        completion: @escaping @Sendable (LastFrame?) -> Void
    ) {
        let ticks = current.timing.rtpTimestamp &- previous.timing.rtpTimestamp
        let rtpTimescale: CMTimeScale = 90_000
        let currentTime = CMTime(seconds: current.timing.arrival, preferredTimescale: rtpTimescale)
        let previousTime = currentTime - CMTime(value: Int64(ticks), timescale: rtpTimescale)
        let midpointTime = currentTime - CMTime(value: Int64(ticks), timescale: rtpTimescale * 2)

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
