//
//  FrameGenerationBackoffTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/19.
//

#if os(macOS)
import Testing

@testable import StreamKit

struct FrameGenerationBackoffTests {
    @Test
    func recordMissWhenMissesKeepComingThenBacksOffOnTheSixth() {
        // Given
        var backoff = FrameGenerationBackoff()

        // When
        let results = (1...6).map { _ in backoff.recordMiss(at: 10) }

        // Then
        #expect(results == [false, false, false, false, false, true])
        #expect(backoff.isActive(at: 10))
    }

    @Test(arguments: [(14.9, true), (15, false)])
    func isActiveThenLastsFiveSeconds(time: Double, isActive: Bool) {
        // Given
        var backoff = FrameGenerationBackoff()

        // When
        for _ in 1...6 { _ = backoff.recordMiss(at: 10) }

        // Then
        #expect(backoff.isActive(at: time) == isActive)
    }

    @Test
    func forgetMissesThenStartsTheCountAgain() {
        // Given
        var backoff = FrameGenerationBackoff()
        for _ in 1...5 { _ = backoff.recordMiss(at: 10) }

        // When
        backoff.forgetMisses()
        let didBackOff = backoff.recordMiss(at: 10)

        // Then
        #expect(!didBackOff)
        #expect(!backoff.isActive(at: 10))
    }
}
#endif
