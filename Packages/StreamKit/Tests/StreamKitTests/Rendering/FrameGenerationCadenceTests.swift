//
//  FrameGenerationCadenceTests.swift
//  StreamKitTests
//
//  Created on 2026/12/10.
//

#if os(macOS)
import Testing

@testable import StreamKit

struct FrameGenerationCadenceTests {
    @Test
    func observeWhenThirtyFPSLocksThenInterpolatesOnlyMotion() {
        // Given
        var cadence = FrameGenerationCadence()

        // When / Then
        #expect(cadence.observe(timestamp: 0, difference: nil) == .original)
        for timestamp: UInt32 in [3_000, 6_000, 9_000] {
            #expect(cadence.observe(timestamp: timestamp, difference: 12) == .original)
        }

        #expect(cadence.observe(timestamp: 12_000, difference: 12) == .thirtyFPS(hasMotion: true))
        #expect(cadence.observe(timestamp: 15_000, difference: 1) == .thirtyFPS(hasMotion: false))
    }

    @Test
    func observeWhenRepeatedSixtyFPSLocksThenReplacesOnlyTheRepeatSlot() {
        // Given
        var cadence = FrameGenerationCadence()

        // When / Then
        #expect(cadence.observe(timestamp: 0, difference: nil) == .original)
        for index in 1...5 {
            let difference = index.isMultiple(of: 2) ? 12.0 : 1.0
            #expect(
                cadence.observe(timestamp: UInt32(index * 1_500), difference: difference)
                    == .original
            )
        }

        #expect(cadence.observe(timestamp: 9_000, difference: 12) == .replaceRepeat)
        #expect(cadence.observe(timestamp: 10_500, difference: 1) == .holdRepeat)
        #expect(cadence.observe(timestamp: 12_000, difference: 12) == .replaceRepeat)
        #expect(cadence.observe(timestamp: 13_500, difference: 12) == .original)
    }

    @Test(arguments: [1.0, 3.0])
    func observeWhenSixtyFPSIsStaticOrUncertainThenKeepsOriginals(difference: Double) {
        // Given
        var cadence = FrameGenerationCadence()
        _ = cadence.observe(timestamp: 0, difference: nil)

        // When / Then
        for index in 1...30 {
            #expect(
                cadence.observe(timestamp: UInt32(index * 1_500), difference: difference)
                    == .original
            )
        }
    }

    @Test(arguments: [(1_500, 1.0), (1_500, 55.0), (3_000, 12.0)])
    func observeWhenDistinctSixtyFPSLocksThenStopsAtACadenceBreak(
        breakTicks: UInt32,
        breakDifference: Double
    ) {
        // Given
        var cadence = FrameGenerationCadence()
        _ = cadence.observe(timestamp: 0, difference: nil)

        // When / Then
        for index in 1...5 {
            #expect(cadence.observe(timestamp: UInt32(index * 1_500), difference: 12) == .original)
        }
        #expect(cadence.observe(timestamp: 9_000, difference: 12) == .sixtyFPS)
        #expect(cadence.observe(timestamp: 10_500, difference: 12) == .sixtyFPS)
        var timestamp = 10_500 + breakTicks
        #expect(cadence.observe(timestamp: timestamp, difference: breakDifference) == .original)
        for _ in 1...5 {
            timestamp += 1_500
            #expect(cadence.observe(timestamp: timestamp, difference: 12) == .original)
        }
        #expect(cadence.observe(timestamp: timestamp + 1_500, difference: 12) == .sixtyFPS)
    }

    @Test
    func observeWhenACutGapOrReversedTimestampBreaksCadenceThenRequiresRelock() {
        // Given
        var cadence = FrameGenerationCadence()
        _ = cadence.observe(timestamp: 0, difference: nil)
        for timestamp: UInt32 in [3_000, 6_000, 9_000, 12_000] {
            _ = cadence.observe(timestamp: timestamp, difference: 12)
        }

        // When / Then
        #expect(cadence.observe(timestamp: 15_000, difference: 55) == .original)
        #expect(cadence.observe(timestamp: 18_000, difference: 12) == .original)
        #expect(cadence.observe(timestamp: 40_000, difference: 12) == .original)
        #expect(cadence.observe(timestamp: 39_000, difference: 12) == .original)
        #expect(cadence.observe(timestamp: 42_000, difference: 12) == .original)
    }

    @Test
    func observeWhenRTPTimestampsJitterAcrossWrapThenRecognizesThirtyFPS() {
        // Given
        var cadence = FrameGenerationCadence()
        var timestamp = UInt32.max - 6_000
        _ = cadence.observe(timestamp: timestamp, difference: nil)

        // When / Then
        for spacing: UInt32 in [2_950, 3_050, 3_000] {
            timestamp &+= spacing
            #expect(cadence.observe(timestamp: timestamp, difference: 12) == .original)
        }

        #expect(
            cadence.observe(timestamp: timestamp &+ 3_025, difference: 12)
                == .thirtyFPS(hasMotion: true)
        )
    }
}
#endif
