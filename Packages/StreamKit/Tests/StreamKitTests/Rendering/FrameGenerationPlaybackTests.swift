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
        let pictures = try [32, 48, 32, 48, 32, 100, 116, 100, 116, 100, 116].map(makePicture)
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.cut")
        let playback = makePlayback(queue: queue, interpolator: FrameInterpolatorStub())

        // When
        let times = replay(pictures, on: queue, to: playback, fps: 30)

        // Then
        let lockedTimes = times.dropFirst(4)
        let intervals = zip(lockedTimes.dropFirst(), lockedTimes).map { $0.0 - $0.1 }
        #expect(intervals.allSatisfy { abs($0 - 1.0 / 30) < 0.001 }, "\(intervals)")
    }

    @Test
    func presentWhenInterpolationKeepsMissingThenLetsRealFramesUseTheOriginalPacing() throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pictures = Array(repeating: [a, b], count: 10).flatMap { $0 }
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.backoff")
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator)
        let start = CACurrentMediaTime()

        // When
        let times = replay(pictures, on: queue, to: playback, fps: 30, start: start)

        // Then
        #expect(interpolator.calls == 6)
        let last = try #require(times.last)
        #expect(abs(last - (start + Double(pictures.count - 1) / 30)) < 0.001)
    }

    @Test
    func presentWhenTheMidpointMissesThenSubmitsTheOriginalRepeatInOrder() throws {
        // Given
        let a = try makePicture(luma: 32)
        let b = try makePicture(luma: 48)
        let pictures = [a, a, b, b, a, a, b, b, a]
        let queue = DispatchQueue(label: "FrameGenerationPlaybackTests.repeat")
        let presented = OSAllocatedUnfairLock(initialState: [LastFrame]())
        let interpolator = FrameInterpolatorStub()
        let playback = makePlayback(queue: queue, interpolator: interpolator, presented: presented)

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
        let pictures = [a, a, b, b, a, a, b, b]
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
        #expect(output.last?.pixelBuffer === b.pixelBuffer)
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

        // When
        _ = replay(pictures, on: queue, to: playback, fps: 60)

        // Then
        #expect(interpolator.calls == 0)
        #expect(presented.withLock { $0.count } == pictures.count)
    }

    @Test
    func presentWhenDisabledDuringInterpolationThenSubmitsOnlyTheOriginal() throws {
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
        let start = CACurrentMediaTime()
        let stillPictureCount = 6
        _ = replay(
            Array(repeating: still, count: stillPictureCount),
            on: queue,
            to: playback,
            fps: 30,
            start: start
        )
        presented.withLock { $0.removeAll() }

        // When
        let finished = DispatchSemaphore(value: 0)
        queue.async {
            _ = submit(
                original,
                timestamp: UInt32(stillPictureCount * 3_000),
                arrival: start + 0.2,
                to: playback
            )
            finished.signal()
        }
        try #require(started.wait(timeout: .now() + 5) == .success)
        playback.setEnabled(false)
        mayComplete.signal()
        try #require(finished.wait(timeout: .now() + 5) == .success)

        // Then
        #expect(returnedMidpoint.wait(timeout: .now()) == .success)
        let output = presented.withLock { $0 }
        #expect(output.count == 1)
        #expect(output.first?.pixelBuffer === original.pixelBuffer)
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
        playback.setEnabled(true)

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
}
#endif
