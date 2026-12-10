//
//  FrameGenerationPlayback.swift
//  StreamKit
//
//  Created on 2026/12/10.
//

#if os(macOS)
import CoreVideo
import Foundation
import QuartzCore
import os

final class FrameGenerationPlayback: @unchecked Sendable {
    struct Counters: Sendable {
        var real = 0
        var generated = 0
        var missed = 0
        var addedDelayMs = 0.0
        var outputIntervalMs = 0.0
        var inputIntervalMs = 0.0
        var lumaDifference = 0.0
        var pixelFormat: OSType = 0
        fileprivate var recentGenerated: [CFTimeInterval] = []
    }

    private struct Control {
        var isEnabled = false
        var wantsHighRefresh = false
        var displaySupportsHighRefresh = false
        var revision = 0

        var isHighRefreshEnabled: Bool {
            wantsHighRefresh && displaySupportsHighRefresh
        }

        func permitted(_ action: FrameGenerationCadence.Action) -> FrameGenerationCadence.Action {
            switch action {
            case .original: .original
            case .sixtyFPS: isHighRefreshEnabled ? action : .original
            case .thirtyFPS, .holdRepeat, .replaceRepeat: isEnabled ? action : .original
            }
        }
    }

    private struct Picture {
        let frame: DecodedFrame
        let luma: [UInt8]
        let presentAt: CFTimeInterval
    }

    private struct Repeat {
        let reference: DecodedFrame
        let buffer: CVPixelBuffer
        let presentAt: CFTimeInterval
    }

    private let presenter: SystemVideoPresenter
    private let queue: DispatchQueue
    private let interpolator: any FrameInterpolating
    private let enqueueSample: @Sendable (CVPixelBuffer, CFTimeInterval) -> Bool
    private let control = OSAllocatedUnfairLock(initialState: Control())
    private let counters = OSAllocatedUnfairLock(initialState: Counters())

    // All playback history and sample enqueues belong to the render queue.
    private var cadence = FrameGenerationCadence()
    private var activeRevision = 0
    private var lastPicture: Picture?
    private var format: FrameInterpolator.Format?
    private var pendingRepeat: Repeat?
    private var repeatID = 0
    private var addedDelay = 0.0
    private var lastEligibleArrival: CFTimeInterval?
    private var recentPlayoutLead: (lead: CFTimeInterval, arrival: CFTimeInterval)?
    private var consecutiveMisses = 0
    private var retryAt: CFTimeInterval?
    private var lastPresentation: CFTimeInterval?
    private var lastEnqueuedAt: CFTimeInterval?
    private let enqueueLead = 0.002
    private let maximumBufferStep = 0.008
    private let lumaGridSize = 32

    init(
        presenter: SystemVideoPresenter,
        queue: DispatchQueue,
        interpolator: any FrameInterpolating,
        enqueueSample: (@Sendable (CVPixelBuffer, CFTimeInterval) -> Bool)? = nil
    ) {
        self.presenter = presenter
        self.queue = queue
        self.interpolator = interpolator
        self.enqueueSample = enqueueSample ?? { presenter.enqueue($0, at: $1) }
    }

    func setEnabled(forThirtyFPSGames: Bool, forSixtyFPSGames: Bool) {
        updateControl {
            $0.isEnabled = forThirtyFPSGames
            $0.wantsHighRefresh = forSixtyFPSGames
        }
    }

    func setDisplaySupportsHighRefresh(_ supportsHighRefresh: Bool) {
        updateControl { $0.displaySupportsHighRefresh = supportsHighRefresh }
    }

    private func updateControl(_ update: @Sendable (inout Control) -> Void) {
        control.withLock {
            let previous = $0
            update(&$0)
            guard
                $0.isEnabled != previous.isEnabled
                    || $0.isHighRefreshEnabled != previous.isHighRefreshEnabled
            else { return }

            $0.revision += 1
            counters.withLock { $0 = Counters() }
        }
    }

    func takeCounters() -> Counters {
        counters.withLock {
            defer {
                $0.real = 0
                $0.generated = 0
                $0.missed = 0
            }

            return $0
        }
    }

    var generatedFramesPerSecond: Double {
        let since = CACurrentMediaTime() - 1

        return counters.withLock { Double($0.recentGenerated.count { $0 > since }) }
    }

    func reset() {
        pendingRepeat = nil
        resetHistory()
        format = nil
        addedDelay = 0
        lastEligibleArrival = nil
        resetBackoff()
        lastPresentation = nil
        lastEnqueuedAt = nil
        counters.withLock { $0 = Counters() }
    }

    func noteQueueDrop() {
        submitPendingRepeat()
        resetHistory()
    }

    func present(
        _ frame: DecodedFrame,
        output: CVPixelBuffer,
        enhancement: EnhancementRequest?,
        ready: DecodedFrameTiming
    ) -> CFTimeInterval {
        let setting = control.withLock { $0 }
        if activeRevision != setting.revision {
            submitPendingRepeat()
            resetHistory()
            lastEligibleArrival = nil
            resetBackoff()
            activeRevision = setting.revision
        }

        let presentation = presenter.presentationTime(for: ready)
        let isEnabled = setting.isEnabled || setting.isHighRefreshEnabled
        let format = isEnabled ? FrameInterpolator.Format(frame.pixelBuffer) : nil
        if self.format != format {
            submitPendingRepeat()
            resetHistory()
            resetBackoff()
            self.format = format
        }

        guard let format, let luma = lumaSamples(frame.pixelBuffer) else {
            submitPendingRepeat()
            resetHistory()
            lastEligibleArrival = nil
            let at = presentationTime(presentation, extraDelay: 0)
            submitOriginal(output, at: at)
            if isEnabled {
                counters.withLock {
                    $0.pixelFormat = CVPixelBufferGetPixelFormatType(frame.pixelBuffer)
                    $0.addedDelayMs = addedDelay * 1000
                }
            }

            return at
        }

        let previous = lastPicture
        let difference = previous.map { lumaDifference($0.luma, luma) }
        let detected = cadence.observe(
            timestamp: frame.timing.rtpTimestamp,
            difference: difference?.mean,
            strongestRegionDifference: difference?.strongestRegion ?? 0
        )
        let action = setting.permitted(detected)
        let targetRate: FrameGenerationRate = action == .sixtyFPS ? .oneHundredTwentyFPS : .sixtyFPS
        let isBackingOff = retryAt.map { ready.arrival < $0 } ?? false
        let canPrepare = action != .original || !setting.isHighRefreshEnabled
        let isReady =
            !isBackingOff && canPrepare && interpolator.prepare(format, targetRate: targetRate)
        let lead = availablePlayoutLead(presentation: presentation, arrival: ready.arrival)
        let delay: Double
        if isReady, action != .original {
            lastEligibleArrival = ready.arrival
            delay = targetRate.addedDelay(availableLead: lead)
        } else if !isBackingOff, let lastEligibleArrival, ready.arrival - lastEligibleArrival < 1 {
            delay = addedDelay
        } else {
            consecutiveMisses = 0
            delay = 0
        }
        let scheduledDelay = min(delay, addedDelay + maximumBufferStep)
        let at = presentationTime(presentation, extraDelay: scheduledDelay)
        lastPicture = Picture(frame: frame, luma: luma, presentAt: at)
        counters.withLock {
            $0.pixelFormat = format.pixelFormat
            $0.addedDelayMs = addedDelay * 1000
            $0.lumaDifference = difference?.mean ?? 0
            $0.inputIntervalMs =
                previous.map {
                    Double(frame.timing.rtpTimestamp &- $0.frame.timing.rtpTimestamp) / 90
                } ?? 0
        }

        if isReady, scheduledDelay == delay, let previous {
            switch action {
            case .holdRepeat:
                submitPendingRepeat()
                holdRepeat(Repeat(reference: previous.frame, buffer: output, presentAt: at))

                return at
            case .replaceRepeat:
                if let repeated = pendingRepeat {
                    pendingRepeat = nil
                    if !submitMidpoint(
                        between: (repeated.reference, frame),
                        at: repeated.presentAt,
                        enhancement: enhancement,
                        targetRate: targetRate
                    ) {
                        submitOriginal(repeated.buffer, at: repeated.presentAt)
                    }
                }
            case .thirtyFPS(hasMotion: true), .sixtyFPS:
                let midpoint = previous.presentAt + (at - previous.presentAt) / 2
                _ = submitMidpoint(
                    between: (previous.frame, frame),
                    at: midpoint,
                    enhancement: enhancement,
                    targetRate: targetRate
                )
            case .original, .thirtyFPS(hasMotion: false):
                break
            }
        }

        submitPendingRepeat()
        submitOriginal(output, at: at)

        return at
    }

    private func availablePlayoutLead(
        presentation: CFTimeInterval,
        arrival: CFTimeInterval
    ) -> CFTimeInterval {
        let observed = max(0, presentation - arrival)
        var lead = observed
        if let recentPlayoutLead {
            let recoveryPerSecond = 0.002
            let elapsed = max(0, arrival - recentPlayoutLead.arrival)
            lead = min(observed, recentPlayoutLead.lead + elapsed * recoveryPerSecond)
        }
        recentPlayoutLead = (lead, arrival)
        return lead
    }

    private func presentationTime(_ base: CFTimeInterval, extraDelay: Double) -> CFTimeInterval {
        addedDelay = max(extraDelay, addedDelay - maximumBufferStep)
        let at = max(base + addedDelay, lastPresentation.map { $0 + 0.001 } ?? base)
        lastPresentation = at

        return at
    }

    private func holdRepeat(_ sample: Repeat) {
        let timeLeft = sample.presentAt - enqueueLead - CACurrentMediaTime()
        guard timeLeft > 0 else {
            recordMiss(at: sample.presentAt)
            submitOriginal(sample.buffer, at: sample.presentAt)

            return
        }

        pendingRepeat = sample
        repeatID += 1
        let id = repeatID
        let presentAt = sample.presentAt
        queue.asyncAfter(deadline: .now() + timeLeft) { [weak self] in
            guard let self, repeatID == id, pendingRepeat != nil else { return }

            recordMiss(at: presentAt)
            submitPendingRepeat()
        }
    }

    private func submitPendingRepeat() {
        guard let sample = pendingRepeat else { return }

        pendingRepeat = nil
        submitOriginal(sample.buffer, at: sample.presentAt)
    }

    private func submitOriginal(_ buffer: CVPixelBuffer, at: CFTimeInterval) {
        _ = enqueue(buffer, at: at, isGenerated: false)
    }

    private func submitMidpoint(
        between frames: (previous: DecodedFrame, current: DecodedFrame),
        at: CFTimeInterval,
        enhancement: EnhancementRequest?,
        targetRate: FrameGenerationRate
    ) -> Bool {
        let timeLimit = targetRate.interpolationTimeLimit(
            decoderArrival: frames.current.timing.arrival
        )
        let deadline = min(at - enqueueLead, timeLimit)
        let output = interpolator.generate(
            previous: frames.previous,
            current: frames.current,
            enhancement: enhancement,
            deadline: deadline
        )
        guard let output,
            control.withLock({
                $0.revision == activeRevision
                    && enqueue(output.pixelBuffer, at: at, isGenerated: true)
            })
        else {
            recordMiss(at: frames.current.timing.arrival)

            return false
        }

        resetBackoff()
        return true
    }

    private func recordMiss(at time: CFTimeInterval) {
        counters.withLock { $0.missed += 1 }
        consecutiveMisses += 1
        guard consecutiveMisses == 6 else { return }

        lastEligibleArrival = nil
        retryAt = time + 5
        consecutiveMisses = 0
    }

    private func resetBackoff() {
        retryAt = nil
        consecutiveMisses = 0
    }

    private func enqueue(_ buffer: CVPixelBuffer, at: CFTimeInterval, isGenerated: Bool) -> Bool {
        guard enqueueSample(buffer, at) else { return false }

        let interval = lastEnqueuedAt.map { (at - $0) * 1000 } ?? 0
        lastEnqueuedAt = at
        counters.withLock {
            $0.outputIntervalMs = interval
            if isGenerated {
                let now = CACurrentMediaTime()
                $0.generated += 1
                $0.recentGenerated.removeAll { $0 <= now - 1 }
                $0.recentGenerated.append(now)
            } else {
                $0.real += 1
            }
        }

        return true
    }

    private func resetHistory() {
        lastPicture = nil
        recentPlayoutLead = nil
        cadence = FrameGenerationCadence()
    }

    private func lumaSamples(_ buffer: CVPixelBuffer) -> [UInt8]? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            return nil
        }

        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }

        let grid = lumaGridSize
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let luma = address.assumingMemoryBound(to: UInt8.self)
        var samples: [UInt8] = []
        samples.reserveCapacity(grid * grid)
        for row in 0..<grid {
            let offset = (row * height + height / 2) / grid * stride
            for column in 0..<grid {
                samples.append(luma[offset + (column * width + width / 2) / grid])
            }
        }
        return samples
    }

    private func lumaDifference(_ previous: [UInt8], _ current: [UInt8]) -> (
        mean: Double, strongestRegion: Double
    ) {
        let regionWidth = 4
        let sampleContributionLimit = 16
        let regionsPerRow = lumaGridSize / regionWidth
        var regionalTotals = [Int](repeating: 0, count: regionsPerRow * regionsPerRow)
        var total = 0

        for row in 0..<lumaGridSize {
            let regionRowStart = row / regionWidth * regionsPerRow
            for column in 0..<lumaGridSize {
                let index = row * lumaGridSize + column
                let delta = abs(Int(current[index]) - Int(previous[index]))
                total += delta
                regionalTotals[regionRowStart + column / regionWidth] += min(
                    delta,
                    sampleContributionLimit
                )
            }
        }

        let strongestRegion = regionalTotals.max() ?? 0
        return (
            Double(total) / Double(current.count),
            Double(strongestRegion) / Double(regionWidth * regionWidth)
        )
    }
}
#endif
