//
//  SystemVideoPresenter.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/09/30.
//

import AVFoundation
import CoreMedia
import CoreVideo
import os

public final class SystemVideoPresenter: @unchecked Sendable {
    public struct PacingCounters: Sendable {
        public var pacingDelayMs: Double
        public var lateFrames: Int
    }

    private struct State {
        var format: CMVideoFormatDescription?
        var pacer: FramePacer?
    }

    public let layer = AVSampleBufferDisplayLayer()

    private let videoRenderer: AVSampleBufferVideoRenderer
    private let lock = OSAllocatedUnfairLock<State>(initialState: State())
    private let log = Logger(category: .render)

    @MainActor
    init() {
        videoRenderer = layer.sampleBufferRenderer
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        layer.controlTimebase = hostClockTimebase()
    }

    private func hostClockTimebase() -> CMTimebase? {
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(
            allocator: nil,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase
        )
        guard let timebase else { return nil }

        CMTimebaseSetTime(timebase, time: CMClockGetTime(CMClockGetHostTimeClock()))
        CMTimebaseSetRate(timebase, rate: 1)

        return timebase
    }

    public func setPacing(_ mode: PacingMode) {
        lock.withLock { state in
            switch state.pacer {
            case nil: state.pacer = FramePacer(mode: mode)
            case .some: state.pacer?.setMode(mode)
            }
        }
    }

    public func takeCounters() -> PacingCounters {
        lock.withLock { state in
            PacingCounters(
                pacingDelayMs: (state.pacer?.delay ?? 0) * 1000,
                lateFrames: state.pacer?.takeLateFrames() ?? 0
            )
        }
    }

    func enqueue(_ pixelBuffer: CVPixelBuffer, timing: DecodedFrameTiming) -> CFTimeInterval {
        let presentAt = realFrameTiming(timing).presentation

        return enqueue(pixelBuffer, at: presentAt) ? presentAt : timing.arrival
    }

    func enqueue(_ pixelBuffer: CVPixelBuffer, at presentAt: CFTimeInterval) -> Bool {
        guard let sample = sampleBuffer(for: pixelBuffer, presentAt: presentAt) else {
            return false
        }

        flushIfFailed()

        videoRenderer.enqueue(sample)

        return true
    }

    func realFrameTiming(
        _ timing: DecodedFrameTiming
    ) -> (presentation: CFTimeInterval, pacingDelay: CFTimeInterval) {
        lock.withLock {
            let presentation =
                $0.pacer?.presentationTime(
                    arrival: timing.arrival,
                    rtp: timing.rtpTimestamp
                ) ?? timing.arrival

            return (presentation, $0.pacer?.delay ?? 0)
        }
    }

    private func sampleBuffer(for pixelBuffer: CVPixelBuffer, presentAt: Double) -> CMSampleBuffer?
    {
        guard let format = formatDescription(for: pixelBuffer) else { return nil }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(seconds: presentAt, preferredTimescale: 1_000_000),
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil,
            imageBuffer: pixelBuffer,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sample
        )
        guard status == noErr else { return nil }

        return sample
    }

    private func formatDescription(for pixelBuffer: CVPixelBuffer) -> CMVideoFormatDescription? {
        let cached = lock.withLock { $0.format }

        if let cached, CMVideoFormatDescriptionMatchesImageBuffer(cached, imageBuffer: pixelBuffer)
        {
            return cached
        }

        var created: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: nil,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &created
        )
        let fresh = created
        lock.withLock { $0.format = fresh }
        return created
    }

    private func flushIfFailed() {
        guard videoRenderer.status == .failed else { return }

        log.error(
            "System video renderer failed: \(String(describing: self.videoRenderer.error), privacy: .public)"
        )
        videoRenderer.flush()
    }

    func clear() {
        videoRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }
}
