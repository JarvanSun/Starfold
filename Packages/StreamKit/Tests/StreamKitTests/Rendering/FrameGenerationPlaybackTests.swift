//
//  FrameGenerationPlaybackTests.swift
//  StreamKitTests
//
//  Created on 2026/12/10.
//

#if os(macOS)
import CoreVideo
import Foundation
import QuartzCore
import Testing
import os

@testable import StreamKit

@MainActor
struct FrameGenerationPlaybackTests {
    @Test
    func presentWhenACutBreaksCadenceThenKeepsThePresentationSpacing() throws {
        // Given
        let beforeCut: [UInt8] = [32, 48, 32, 48, 32, 48, 32, 48]
        let afterCut: [UInt8] = [100, 116, 100, 116, 100, 116]
        let pictures = try (beforeCut + afterCut).map(makePicture)
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.cut")
        let playback = makePlayback(queue: queue, interpolator: FrameInterpolatorStub())

        // When
        let times = replay(pictures, on: queue, to: playback, fps: 30)

        // Then
        let lockedTimes = times.dropFirst(beforeCut.count - 1)
        let intervals = zip(lockedTimes.dropFirst(), lockedTimes).map { $0.0 - $0.1 }
        #expect(intervals.allSatisfy { abs($0 - 1.0 / 30) < 0.001 }, "\(intervals)")
    }

    @Test
    func presentWhenFrameGenerationIsTurnedOffThenReleasesTheInterpolator() throws {
        // Given
        let pictures = try [UInt8](repeating: 32, count: 2).map(makePicture)
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.release")
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator)
        _ = replay(pictures, on: queue, to: playback, fps: 30)
        let releasesWhileOn = interpolator.releases

        // When
        playback.setEnabled(forThirtyFPSGames: false, forSixtyFPSGames: false)
        _ = replay(pictures, on: queue, to: playback, fps: 30)

        // Then
        #expect(releasesWhileOn == 0)
        #expect(interpolator.releases == 1)
    }

    @Test(arguments: [30, 60])
    func presentWhenInterpolationKeepsMissingThenLetsRealFramesUseTheOriginalPacing(
        fps: Int
    ) throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pictures = Array(repeating: [a, b], count: 10).flatMap { $0 }
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.backoff")
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator, presented: presented)
        playback.setEnabled(forThirtyFPSGames: fps == 30, forSixtyFPSGames: fps == 60)
        playback.setDisplaySupportsHighRefresh(true)
        let start = CACurrentMediaTime()

        // When
        let times = replay(pictures, on: queue, to: playback, fps: fps, start: start)

        // Then
        #expect(interpolator.calls == 6)
        let output = presented.withLock { $0 }
        #expect(output.count == pictures.count)
        #expect(zip(output, pictures).allSatisfy { $0.0.pixelBuffer === $0.1.pixelBuffer })
        let last = try #require(times.last)
        #expect(abs(last - (start + Double(pictures.count - 1) / Double(fps))) < 0.001)
    }

    @Test(arguments: [30, 60])
    func presentWhenRetryingAfterMissesThenRestoresBufferGradually(fps: Int) throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pictures = Array(repeating: [a, b], count: (6 * fps) / 2).flatMap { $0 }
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.retry")
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator)
        playback.setEnabled(forThirtyFPSGames: fps == 30, forSixtyFPSGames: fps == 60)
        playback.setDisplaySupportsHighRefresh(true)

        // When
        let times = replay(pictures, on: queue, to: playback, fps: fps)

        // Then
        #expect(interpolator.calls == 12)
        let retryTimes = times.dropFirst(5 * fps)
        let retryIntervals = zip(retryTimes.dropFirst(), retryTimes).map { $0.0 - $0.1 }
        #expect(retryIntervals.allSatisfy { $0 <= 1.0 / Double(fps) + 0.008_001 })
    }

    @Test
    func presentWhenMotionResumesAfterAStillSceneThenRestoresBufferGradually() throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let midpoint = try makePicture(luma: 40)
        let moving = Array(repeating: [a, b], count: 6).flatMap { $0 }
        let still = Array(repeating: b, count: 90)
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.motionResumes")
        let interpolator = FrameInterpolatorStub { midpoint }
        let playback = makePlayback(queue: queue, interpolator: interpolator)
        playback.setEnabled(forThirtyFPSGames: false, forSixtyFPSGames: true)
        playback.setDisplaySupportsHighRefresh(true)
        let start = CACurrentMediaTime()

        // When
        let times = replay(moving + still + moving, on: queue, to: playback, fps: 60, start: start)

        // Then
        let resumeIndex = moving.count + still.count
        #expect(abs(times[resumeIndex - 1] - (start + Double(resumeIndex - 1) / 60)) < 0.001)
        #expect(playback.takeCounters().generated > 6)
        let intervals = zip(times.dropFirst(), times).map { $0.0 - $0.1 }
        #expect(intervals.allSatisfy { $0 <= 1.0 / 60 + 0.008_001 })
    }

    @Test(arguments: [30, 60])
    func presentWhenOnlyASmallObjectMovesThenSmoothsTheThirtyFPSGame(fps: Int) throws {
        // Given
        let a = try makePicture(luma: 48)
        let b = try makePicture(luma: 48)
        try paint(a, columns: 4..<8, rows: 8..<16)
        try paint(b, columns: 12..<16, rows: 8..<16)
        let midpoint = try makePicture(luma: 72)
        let sequence = fps == 30 ? [a, b] : [a, a, b, b]
        let pictures = Array(repeating: sequence, count: 12).flatMap { $0 } + [a]
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.localizedMotion")
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let playback = makePlayback(
            queue: queue,
            interpolator: FrameInterpolatorStub { midpoint },
            presented: presented
        )

        // When
        _ = replay(pictures, on: queue, to: playback, fps: fps, start: CACurrentMediaTime() + 1)

        // Then
        let output = presented.withLock { $0 }
        let expected = [midpoint, b, midpoint, a, midpoint, b, midpoint, a]
        let tail = output.suffix(expected.count)
        #expect(tail.count == expected.count)
        #expect(zip(tail, expected).allSatisfy { $0.0.pixelBuffer === $0.1.pixelBuffer })
        if fps == 60 {
            #expect(output.count == pictures.count)
        }
    }

    @Test
    func presentWhenRepeatsContainIsolatedNoiseThenKeepsOriginals() throws {
        // Given
        let still = try makePicture(luma: 48)
        let noisy = try makePicture(luma: 49)
        for row in stride(from: 0, to: 32, by: 8) {
            for column in stride(from: 0, to: 32, by: 8) {
                try paint(noisy, columns: column..<(column + 1), rows: row..<(row + 1))
            }
        }
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.noisyRepeats")
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator)
        playback.setEnabled(forThirtyFPSGames: true, forSixtyFPSGames: true)
        playback.setDisplaySupportsHighRefresh(true)
        let pictures = Array(repeating: [still, still, noisy, noisy], count: 12).flatMap { $0 }

        // When
        _ = replay(pictures, on: queue, to: playback, fps: 60)

        // Then
        #expect(interpolator.calls == 0)
        #expect(playback.takeCounters().real == pictures.count)
    }

    @Test
    func presentWhenJitterConsumesPacingDelayThenReservesTimeForRepeatReplacement() throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let midpoint = try makePicture(luma: 40)
        let presenter = SystemVideoPresenter()
        presenter.setPacing(.lowLatency)
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.jitter")
        let submittedMidpoints = OSAllocatedUnfairLock(initialState: [CFTimeInterval]())
        let playback = FrameGenerationPlayback(
            presenter: presenter,
            queue: queue,
            interpolator: FrameInterpolatorStub { midpoint },
            enqueueSample: { buffer, at in
                if buffer === midpoint.pixelBuffer {
                    submittedMidpoints.withLock { $0.append(at) }
                }
                return true
            }
        )
        playback.setEnabled(forThirtyFPSGames: true, forSixtyFPSGames: false)
        let start = CACurrentMediaTime().rounded(.up) + 1

        // When
        let arrivals = (0...120).map { index -> CFTimeInterval in
            let transit = index.isMultiple(of: 2) ? 0.018 : 0.011
            let jitter = index.isMultiple(of: 60) ? 0 : transit
            return start + Double(index) / 60 + jitter
        }
        queue.sync {
            for (index, arrival) in arrivals.enumerated() {
                _ = submit(
                    index / 2 % 2 == 0 ? a : b,
                    timestamp: UInt32(index * 1_500),
                    arrival: arrival,
                    to: playback
                )
            }
        }

        // Then
        let midpoints = submittedMidpoints.withLock { $0 }
        try #require(midpoints.count >= 30)
        let secondSources = stride(from: 62, through: 120, by: 2).map { arrivals[$0] }
        let enqueueLead = 0.002
        let budgets = zip(midpoints.suffix(30), secondSources).map { $0.0 - $0.1 - enqueueLead }
        #expect(budgets.allSatisfy { $0 >= 0.012 })
        #expect(playback.takeCounters().addedDelayMs <= 32)
    }

    @Test(arguments: [false, true])
    func presentWhenTheMidpointMissesThenSubmitsTheOriginalRepeatInOrder(highRefresh: Bool) throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pictures = [a, a, b, b, a, a, b, b, a, a, b]
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.repeat")
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator, presented: presented)
        playback.setEnabled(forThirtyFPSGames: true, forSixtyFPSGames: highRefresh)
        playback.setDisplaySupportsHighRefresh(true)

        // When
        _ = replay(pictures, on: queue, to: playback, fps: 60, start: CACurrentMediaTime() + 1)

        // Then
        #expect(interpolator.calls == 1)
        let output = presented.withLock { $0 }
        #expect(output.count == pictures.count)
        #expect(zip(output, pictures).allSatisfy { $0.0.pixelBuffer === $0.1.pixelBuffer })
    }

    @Test
    func presentWhenTheStreamStopsOnARepeatThenSubmitsTheHeldOriginal() async throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pictures = [a, a, b, b, a, a, b, b, a, a]
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.repeatTimeout")
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator, presented: presented)

        let expectedCount = pictures.count

        // When
        _ = replay(pictures, on: queue, to: playback, fps: 60)
        let didPresent = await Task.detached {
            await Eventually().holds { presented.withLock { $0.count == expectedCount } }
        }.value

        // Then
        #expect(didPresent)
        #expect(interpolator.calls == 0)
        let output = presented.withLock { $0 }
        #expect(output.last?.pixelBuffer === a.pixelBuffer)
    }

    @Test
    func presentWhenEvery60FPSPictureIsDistinctThenNeverInterpolates() throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pictures = Array(repeating: [a, b], count: 10).flatMap { $0 }
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.native60")
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator, presented: presented)
        playback.setDisplaySupportsHighRefresh(true)

        // When
        _ = replay(pictures, on: queue, to: playback, fps: 60)

        // Then
        #expect(interpolator.calls == 0)
        #expect(presented.withLock { $0.count } == pictures.count)
    }

    @Test
    func presentWhenHighRefreshIsEnabledThenInterleavesMidpointsOnlyOnASupportedDisplay() throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let midpoint = try makePicture(luma: 40)
        let pictures = Array(repeating: [a, b], count: 10).flatMap { $0 }
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.highRefresh")
        let samples = OSAllocatedUnfairLock(initialState: [(LastFrame, CFTimeInterval)]())
        let interpolator = FrameInterpolatorStub { midpoint }
        let playback = FrameGenerationPlayback(
            presenter: SystemVideoPresenter(),
            queue: queue,
            interpolator: interpolator,
            enqueueSample: { buffer, at in
                let picture = LastFrame(pixelBuffer: buffer)
                samples.withLock { $0.append((picture, at)) }
                return true
            }
        )
        playback.setEnabled(forThirtyFPSGames: false, forSixtyFPSGames: true)
        let start = CACurrentMediaTime() + 1

        // When / Then
        _ = replay(pictures, on: queue, to: playback, fps: 60, start: start)
        #expect(interpolator.calls == 0)
        #expect(samples.withLock { $0.count } == pictures.count)
        samples.withLock { $0.removeAll() }

        playback.setDisplaySupportsHighRefresh(true)
        let playbackStart = start + 1
        let scheduled = replay(pictures, on: queue, to: playback, fps: 60, start: playbackStart)
        let output = samples.withLock { $0 }
        #expect(interpolator.calls == pictures.count - 8)
        let originals = output.filter { $0.0.pixelBuffer !== midpoint.pixelBuffer }
        #expect(originals.count == pictures.count)
        #expect(zip(originals, pictures).allSatisfy { $0.0.0.pixelBuffer === $0.1.pixelBuffer })
        let addedDelays = scheduled.enumerated().map {
            $0.element - playbackStart - Double($0.offset) / 60
        }
        #expect(addedDelays.allSatisfy { $0 <= 0.024_001 })
        let midpoints = output.filter { $0.0.pixelBuffer === midpoint.pixelBuffer }
        #expect(interpolator.attempts.count == midpoints.count)
        for (attempt, sample) in zip(interpolator.attempts, midpoints) {
            #expect(attempt.deadline <= attempt.arrival + 0.016)
            #expect(attempt.deadline <= sample.1 - 0.002)
        }
        let locked = output.dropFirst(9)
        let intervals = zip(locked.dropFirst(), locked).map { $0.0.1 - $0.1.1 }
        #expect(intervals.allSatisfy { abs($0 - 1.0 / 120) < 0.000_001 })
    }

    @Test(arguments: [30, 60])
    func presentWhenOnlyHighRefreshIsEnabledThenLeavesThirtyFPSGamesAlone(fps: Int) throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pair = fps == 30 ? [a, b] : [a, a, b, b]
        let pictures = Array(repeating: pair, count: 8).flatMap { $0 }
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.thirtyFPSGame")
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator, presented: presented)
        playback.setEnabled(forThirtyFPSGames: false, forSixtyFPSGames: true)
        playback.setDisplaySupportsHighRefresh(true)

        // When
        _ = replay(pictures, on: queue, to: playback, fps: fps)

        // Then
        #expect(interpolator.calls == 0)
        #expect(presented.withLock { $0.count } == pictures.count)
    }

    @Test(arguments: [false, true])
    func presentWhenEligibilityChangesDuringInterpolationThenSubmitsOnlyTheOriginal(
        highRefresh: Bool
    ) throws {
        // Given
        let still = try makePicture(luma: 32)
        let original = try makePicture(luma: 48)
        let midpoint = try makePicture(luma: 40)
        let started = DispatchSemaphore(value: 0)
        let mayComplete = DispatchSemaphore(value: 0)
        let returnedMidpoint = DispatchSemaphore(value: 0)
        let interpolator = FrameInterpolatorStub {
            started.signal()
            guard mayComplete.wait(timeout: .now() + 5) == .success else { return nil }

            returnedMidpoint.signal()
            return midpoint
        }
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.render")
        let playback = makePlayback(queue: queue, interpolator: interpolator, presented: presented)
        playback.setEnabled(forThirtyFPSGames: !highRefresh, forSixtyFPSGames: highRefresh)
        playback.setDisplaySupportsHighRefresh(true)
        let start = CACurrentMediaTime()
        let fps = highRefresh ? 60 : 30
        let leadIn =
            highRefresh
            ? [still, original, still, original, still, original, still, original]
            : Array(repeating: still, count: 8)
        _ = replay(
            leadIn,
            on: queue,
            to: playback,
            fps: fps,
            start: start
        )
        presented.withLock { $0.removeAll() }

        // When
        let finished = DispatchSemaphore(value: 0)
        let next = highRefresh ? still : original
        let timestamp = UInt32(leadIn.count * (90_000 / fps))
        let arrival = start + Double(leadIn.count) / Double(fps)
        queue.async {
            _ = submit(
                next,
                timestamp: timestamp,
                arrival: arrival,
                to: playback
            )
            finished.signal()
        }
        try #require(started.wait(timeout: .now() + 5) == .success)
        if highRefresh {
            playback.setDisplaySupportsHighRefresh(false)
        } else {
            playback.setEnabled(forThirtyFPSGames: false, forSixtyFPSGames: false)
        }
        mayComplete.signal()
        try #require(finished.wait(timeout: .now() + 5) == .success)

        // Then
        #expect(returnedMidpoint.wait(timeout: .now()) == .success)
        let output = presented.withLock { $0 }
        #expect(output.count == 1)
        #expect(output.first?.pixelBuffer === next.pixelBuffer)
    }
}

private extension FrameGenerationPlaybackTests {
    func makePlayback(
        queue: DispatchQueue,
        interpolator: FrameInterpolatorStub,
        presented: OSAllocatedUnfairLock<[LastFrame]> = .init(initialState: [])
    ) -> FrameGenerationPlayback {
        let playback = FrameGenerationPlayback(
            presenter: SystemVideoPresenter(),
            queue: queue,
            interpolator: interpolator,
            enqueueSample: { buffer, _ in
                let picture = LastFrame(pixelBuffer: buffer)
                presented.withLock { $0.append(picture) }
                return true
            }
        )
        playback.setEnabled(forThirtyFPSGames: true, forSixtyFPSGames: false)

        return playback
    }

    func replay(
        _ pictures: [LastFrame],
        on queue: DispatchQueue,
        to playback: FrameGenerationPlayback,
        fps: Int,
        start: CFTimeInterval = CACurrentMediaTime()
    ) -> [CFTimeInterval] {
        queue.sync {
            pictures.enumerated().map { index, picture in
                submit(
                    picture,
                    timestamp: UInt32(index * (90_000 / fps)),
                    arrival: start + Double(index) / Double(fps),
                    to: playback
                )
            }
        }
    }

    nonisolated func submit(
        _ picture: LastFrame,
        timestamp: UInt32,
        arrival: CFTimeInterval,
        to playback: FrameGenerationPlayback
    ) -> CFTimeInterval {
        let timing = DecodedFrameTiming(rtpTimestamp: timestamp, arrival: arrival)

        return playback.present(
            DecodedFrame(pixelBuffer: picture.pixelBuffer, timing: timing),
            output: picture.pixelBuffer,
            enhancement: nil,
            ready: timing
        )
    }

    func makePicture(luma: UInt8) throws -> LastFrame {
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil,
            32,
            32,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            attributes,
            &buffer
        )
        try #require(status == kCVReturnSuccess)
        let picture = try #require(buffer)
        try #require(CVPixelBufferLockBaseAddress(picture, []) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(picture, []) }

        let address = try #require(CVPixelBufferGetBaseAddressOfPlane(picture, 0))
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        address.initializeMemory(
            as: UInt8.self,
            repeating: luma,
            count: rowBytes * CVPixelBufferGetHeightOfPlane(picture, 0)
        )
        return LastFrame(pixelBuffer: picture)
    }

    func paint(_ picture: LastFrame, columns: Range<Int>, rows: Range<Int>) throws {
        let buffer = picture.pixelBuffer
        try #require(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let address = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        for row in rows {
            (address + row * stride + columns.lowerBound)
                .initializeMemory(as: UInt8.self, repeating: 96, count: columns.count)
        }
    }
}
#endif
