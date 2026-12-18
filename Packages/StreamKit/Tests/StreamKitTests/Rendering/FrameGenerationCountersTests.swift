//
//  FrameGenerationCountersTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/18.
//

#if os(macOS)
import Testing

@testable import StreamKit

struct FrameGenerationCountersTests {
    @Test
    func generatedFramesPerSecondThenCountsOnlyTheLastSecond() {
        // Given
        var counters = FrameGenerationCounters()

        // When
        counters.recordGenerated(at: 10)
        counters.recordGenerated(at: 10.6)
        counters.recordGenerated(at: 10.9)

        // Then
        #expect(counters.generatedFramesPerSecond(at: 11.2) == 2)
    }

    @Test
    func takeIntervalThenReturnsTheCountsAndStartsThemAgain() {
        // Given
        var counters = FrameGenerationCounters()
        counters.real = 3
        counters.missed = 1
        counters.addedDelayMs = 16
        counters.recordGenerated(at: 10)

        // When
        let interval = counters.takeInterval()

        // Then
        #expect(interval.real == 3)
        #expect(interval.generated == 1)
        #expect(interval.missed == 1)
        #expect(counters.real == 0)
        #expect(counters.generated == 0)
        #expect(counters.missed == 0)
        #expect(counters.addedDelayMs == 16)
    }
}
#endif
