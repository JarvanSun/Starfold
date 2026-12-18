//
//  RenderEnhancementsTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/19.
//

import Testing

@testable import StreamKit

struct RenderEnhancementsTests {
    @Test
    func isFilteringWhenEverythingIsOffThenIsFalse() {
        // Given / When
        let enhancements = makeEnhancements()

        // Then
        #expect(!enhancements.isFiltering)
    }

    @Test(
        arguments: [
            \RenderEnhancements.isUpscaling, \.isDeblocking, \.isDebanding, \.isDenoising,
        ]
    )
    func isFilteringWhenOneFilterIsOnThenIsTrue(
        filter: WritableKeyPath<RenderEnhancements, Bool> & Sendable
    ) {
        // Given
        var enhancements = makeEnhancements()

        // When
        enhancements[keyPath: filter] = true

        // Then
        #expect(enhancements.isFiltering)
    }

    @Test
    func isFilteringWhenSharpeningThenIsTrue() {
        // Given
        var enhancements = makeEnhancements()

        // When
        enhancements.sharpening = 0.3

        // Then
        #expect(enhancements.isFiltering)
    }
}

private extension RenderEnhancementsTests {
    func makeEnhancements() -> RenderEnhancements {
        .init(isUpscaling: false, sharpening: 0, fit: .fit, isToneMappingHDR: false)
    }
}
