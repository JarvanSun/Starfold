//
//  TemporalHistoryTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/18.
//

import Metal
import Testing

@testable import StreamKit

@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a Metal device"))
struct TemporalHistoryTests {
    @Test
    func takeWhenNothingIsRecordedThenIsNil() {
        // Given
        var history = TemporalHistory()

        // When
        let picture = history.take()

        // Then
        #expect(picture == nil)
    }

    @Test
    func takeThenHandsThePictureOverOnce() throws {
        // Given
        var history = TemporalHistory()
        history.record(try makeTexture(), at: 0)

        // When
        let first = history.take()
        let second = history.take()

        // Then
        #expect(first != nil)
        #expect(second == nil)
    }

    @Test
    func recordThenAlternatesTheSlot() throws {
        // Given
        var history = TemporalHistory()
        let first = history.nextRole

        // When
        history.record(try makeTexture(), at: 0)

        // Then
        #expect(first == .historyA)
        #expect(history.nextRole == .historyB)
    }

    @Test(arguments: [(0.05, true), (0.2, false)])
    func matchesThenNeedsARecentPicture(elapsed: Double, isMatch: Bool) throws {
        // Given
        let picture = TemporalHistory.Picture(texture: try makeTexture(), recordedAt: 10)

        // When
        let matches = picture.matches(try makeTexture(), at: 10 + elapsed)

        // Then
        #expect(matches == isMatch)
    }

    @Test
    func matchesWhenTheSizeChangedThenIsFalse() throws {
        // Given
        let picture = TemporalHistory.Picture(texture: try makeTexture(), recordedAt: 10)

        // When
        let matches = picture.matches(try makeTexture(width: 32), at: 10)

        // Then
        #expect(!matches)
    }
}

private extension TemporalHistoryTests {
    func makeTexture(width: Int = 16) throws -> MTLTexture {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r16Float,
            width: width,
            height: 16,
            mipmapped: false
        )

        return try #require(device.makeTexture(descriptor: descriptor))
    }
}
