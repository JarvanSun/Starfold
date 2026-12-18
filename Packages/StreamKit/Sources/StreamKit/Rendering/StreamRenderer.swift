//
//  StreamRenderer.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/09/28.
//

import CoreImage
import CoreVideo
import Foundation
import Metal
import QuartzCore
import os

#if canImport(MetalFX)
import MetalFX
#endif

#if os(macOS)
import VideoToolbox
#endif

public final class StreamRenderer: VideoFrameReceiving, @unchecked Sendable {
    private struct PendingState {
        var onFirstFrame: (@Sendable () -> Void)?

        var frames: [DecodedFrame] = []
        var isDrainScheduled = false
        var hadQueueDrop = false
        var enhancements = RenderEnhancements(
            isUpscaling: false,
            sharpening: 0,
            fit: .fit,
            isToneMappingHDR: false
        )
        var drawableSize = CGSize.zero
        var displayMs: Double?
        var pictureEngine: String?
        var upscaledTo: CGSize?
        var lastFrame: LastFrame?
    }

    public let systemVideoPresenter: SystemVideoPresenter

    private let keepsLastFrame: Bool
    private let frameEnhancer: FrameEnhancer
    private let queue = DispatchQueue(label: "StreamKit.render", qos: .userInteractive)
    private let lock = OSAllocatedUnfairLock<PendingState>(initialState: PendingState())

    #if os(macOS)
    private let frameGeneration: FrameGenerationPlayback

    public static let supportsFrameGeneration = VTLowLatencyFrameInterpolationConfiguration
        .isSupported

    public var generatedFramesPerSecond: Double {
        frameGeneration.generatedFramesPerSecond
    }

    #endif

    public var pictureEngine: String? { lock.withLock { $0.pictureEngine } }

    public static var supportsTVMetalFX: Bool {
        #if os(tvOS) && canImport(MetalFX)
        guard #available(tvOS 27.2, *), let device = MTLCreateSystemDefaultDevice() else {
            return false
        }
        return MTLFXSpatialScalerDescriptor.supportsDevice(device)
        #else
        return false
        #endif
    }

    public var upscaledTo: CGSize? {
        lock.withLock { $0.upscaledTo }
    }

    public var isToneMapping: Bool {
        lock.withLock { $0.enhancements.isToneMappingHDR }
    }

    public var displayLatencyMs: Double? {
        lock.withLock { $0.displayMs }
    }

    @MainActor
    public init?(keepsLastFrame: Bool) {
        guard let device = MTLCreateSystemDefaultDevice(),
            let frameEnhancer = FrameEnhancer(metalDevice: device)
        else { return nil }

        systemVideoPresenter = SystemVideoPresenter()
        self.keepsLastFrame = keepsLastFrame
        self.frameEnhancer = frameEnhancer
        #if os(macOS)
        frameGeneration = FrameGenerationPlayback(
            presenter: systemVideoPresenter,
            queue: queue,
            interpolator: FrameInterpolator(metalDevice: device)
        )
        #endif
    }

    public func notifyFirstFrame(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { $0.onFirstFrame = handler }
    }

    public func setEnhancements(_ enhancements: RenderEnhancements) {
        lock.withLock { $0.enhancements = enhancements }
    }

    #if os(macOS)
    public func setFrameGenerationEnabled(forThirtyFPSGames: Bool, forSixtyFPSGames: Bool) {
        frameGeneration.setEnabled(
            forThirtyFPSGames: forThirtyFPSGames && Self.supportsFrameGeneration,
            forSixtyFPSGames: forSixtyFPSGames && Self.supportsFrameGeneration
        )
    }

    public func setDisplaySupportsHighRefresh(_ supportsHighRefresh: Bool) {
        frameGeneration.setDisplaySupportsHighRefresh(supportsHighRefresh)
    }

    public func logFrameGeneration() {
        let counters = frameGeneration.takeCounters()
        let log = Logger(category: .render)
        log.info(
            "Frame generation 5s: real \(counters.real), generated \(counters.generated), missed \(counters.missed), extra delay \(counters.addedDelayMs, format: .fixed(precision: 1)) ms, input/output interval \(counters.inputIntervalMs, format: .fixed(precision: 1))/\(counters.outputIntervalMs, format: .fixed(precision: 1)) ms, luma difference \(counters.lumaDifference, format: .fixed(precision: 1)), pixel format \(counters.pixelFormat, format: .hex)"
        )
    }
    #endif

    public func setDrawableSize(_ size: CGSize) {
        guard size.width >= 1, size.height >= 1 else { return }

        lock.withLock { $0.drawableSize = size }
    }

    public func render(_ pixelBuffer: CVPixelBuffer, timing: DecodedFrameTiming) {
        if keepsLastFrame {
            let lastFrame = LastFrame(pixelBuffer: pixelBuffer)
            lock.withLock { $0.lastFrame = lastFrame }
        }

        #if os(tvOS)
        let process = lock.withLock { state in
            let e = state.enhancements
            return e.isUpscaling || e.cleanBlocks || e.deband || e.temporal || e.sharpening > 0
                || state.isDrainScheduled
        }
        if process {
            schedule(DecodedFrame(pixelBuffer: pixelBuffer, timing: timing))
            return
        }
        lock.withLock {
            $0.pictureEngine = nil
            $0.upscaledTo = nil
        }
        let shownAt = systemVideoPresenter.enqueue(pixelBuffer, timing: timing)
        recordDisplayLatency((shownAt - timing.arrival) * 1000)
        fireFirstFrame()
        #elseif os(visionOS)
        let shownAt = systemVideoPresenter.enqueue(pixelBuffer, timing: timing)
        recordDisplayLatency((shownAt - timing.arrival) * 1000)

        fireFirstFrame()
        #else
        schedule(DecodedFrame(pixelBuffer: pixelBuffer, timing: timing))
        #endif
    }

    private func recordDisplayLatency(_ milliseconds: Double) {
        guard milliseconds >= 0, milliseconds < 1000 else { return }

        let latencySmoothing = 0.1

        lock.withLock { state in
            state.displayMs =
                state.displayMs.map { $0 + (milliseconds - $0) * latencySmoothing } ?? milliseconds
        }
    }

    private func fireFirstFrame() {
        let onFirstFrame = lock.withLock { state in
            defer { state.onFirstFrame = nil }

            return state.onFirstFrame
        }
        onFirstFrame?()
    }

    private func schedule(_ frame: DecodedFrame) {
        let maximumPendingFrames = maximumPendingFrames
        let shouldSchedule = lock.withLock { state in
            state.frames.append(frame)

            if state.frames.count > maximumPendingFrames {
                state.frames.removeFirst()
                state.hadQueueDrop = true
            }

            guard !state.isDrainScheduled else { return false }

            state.isDrainScheduled = true
            return true
        }

        if shouldSchedule {
            queue.async { [self] in drainPending() }
        }
    }

    private func drainPending() {
        while let (frame, enhancements, drawableSize, hadQueueDrop) = nextPendingFrame() {
            autoreleasepool {
                present(
                    frame,
                    enhancements: enhancements,
                    drawableSize: drawableSize,
                    hadQueueDrop: hadQueueDrop
                )
            }
        }
    }

    private func nextPendingFrame() -> (DecodedFrame, RenderEnhancements, CGSize, Bool)? {
        lock.withLock { state in
            guard !state.frames.isEmpty else {
                state.isDrainScheduled = false

                return nil
            }

            defer { state.hadQueueDrop = false }

            return (
                state.frames.removeFirst(), state.enhancements, state.drawableSize,
                state.hadQueueDrop
            )
        }
    }

    private func present(
        _ frame: DecodedFrame,
        enhancements: RenderEnhancements,
        drawableSize: CGSize,
        hadQueueDrop: Bool
    ) {
        #if os(tvOS)
        let pixelBuffer = frame.pixelBuffer
        let request = EnhancementRequest(
            isUpscaling: enhancements.isUpscaling,
            sharpening: enhancements.sharpening,
            fit: enhancements.fit,
            isToneMappingHDR: false,
            drawableSize: drawableSize,
            cleanBlocks: enhancements.cleanBlocks,
            deband: enhancements.deband,
            temporal: enhancements.temporal
        )
        let output = frameEnhancer.enhanceTV(pixelBuffer, request: request) ?? pixelBuffer
        lock.withLock { $0.pictureEngine = frameEnhancer.activeEngine }
        #else
        let request = enhancementRequest(enhancements, drawableSize: drawableSize)
        let output: CVPixelBuffer
        if let request {
            guard let enhanced = frameEnhancer.enhance(frame.pixelBuffer, request: request) else {
                #if os(macOS)
                lock.withLock { $0.hadQueueDrop = true }
                #endif

                return
            }

            output = enhanced
        } else {
            output = frame.pixelBuffer
        }

        #endif
        recordUpscaledSize(of: output, from: frame.pixelBuffer)

        let ready = DecodedFrameTiming(
            rtpTimestamp: frame.timing.rtpTimestamp,
            arrival: CACurrentMediaTime()
        )
        #if os(macOS)
        if hadQueueDrop {
            frameGeneration.noteQueueDrop()
        }
        let shownAt = frameGeneration.present(
            frame,
            output: output,
            enhancement: request,
            ready: ready
        )
        #else
        let shownAt = systemVideoPresenter.enqueue(output, timing: ready)
        #endif
        recordDisplayLatency((shownAt - frame.timing.arrival) * 1000)

        fireFirstFrame()
    }

    private func enhancementRequest(
        _ enhancements: RenderEnhancements,
        drawableSize: CGSize
    ) -> EnhancementRequest? {
        let isUpscaling = enhancements.isUpscaling && frameEnhancer.supportsUpscaling
        let sharpeningThreshold: Float = 0.001
        let isSharpening = enhancements.sharpening > sharpeningThreshold
        let isEnhancing = isUpscaling || isSharpening || enhancements.isToneMappingHDR
        guard isEnhancing else { return nil }

        return EnhancementRequest(
            isUpscaling: isUpscaling,
            sharpening: isSharpening ? enhancements.sharpening : 0,
            fit: enhancements.fit,
            isToneMappingHDR: enhancements.isToneMappingHDR,
            drawableSize: drawableSize
        )
    }

    private func recordUpscaledSize(of output: CVPixelBuffer, from input: CVPixelBuffer) {
        let size = CGSize(
            width: CVPixelBufferGetWidth(output),
            height: CVPixelBufferGetHeight(output)
        )
        let upscaledTo = size.width > CGFloat(CVPixelBufferGetWidth(input)) ? size : nil
        lock.withLock { $0.upscaledTo = upscaledTo }
    }

    private var maximumPendingFrames: Int { 6 }

    public func lastFrameImage() -> CGImage? {
        guard let buffer = lock.withLock({ $0.lastFrame })?.pixelBuffer else { return nil }

        let image = CIImage(cvPixelBuffer: buffer)
        let lastFrameMaximumWidth: CGFloat = 640
        let scale = min(1, lastFrameMaximumWidth / image.extent.width)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }

    public func clear() {
        lock.withLock { $0.lastFrame = nil }
        #if os(visionOS)
        systemVideoPresenter.clear()
        #else
        lock.withLock {
            $0.frames.removeAll()
            $0.hadQueueDrop = false
        }

        queue.async { [self] in
            #if os(macOS)
            frameGeneration.reset()
            #endif
            systemVideoPresenter.clear()
            frameEnhancer.clear()
        }
        #endif
    }
}
