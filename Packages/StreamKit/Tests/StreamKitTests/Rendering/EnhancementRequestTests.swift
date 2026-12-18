//
//  EnhancementRequestTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/18.
//

import CoreGraphics
import Testing

@testable import StreamKit

struct EnhancementRequestTests {
    @Test
    func filteredSizeWhenNotUpscalingThenIsTheSourceSize() {
        // Given
        let request = makeRequest(isUpscaling: false)

        // When
        let size = request.filteredSize(source: quadHD)

        // Then
        #expect(size == quadHD)
    }

    @Test
    func filteredSizeWhenTheScreenIsLargerThanUltraHDThenStopsAtUltraHD() {
        // Given
        let request = makeRequest(isUpscaling: true)

        // When
        let size = request.filteredSize(source: quadHD)

        // Then
        #expect(size == CGSize(width: 3840, height: 2160))
    }

    @Test
    func filteredSizeWhenTheScreenIsNoLargerThanTheSourceThenIsTheSourceSize() {
        // Given
        let request = makeRequest(isUpscaling: true, drawableSize: quadHD)

        // When
        let size = request.filteredSize(source: quadHD)

        // Then
        #expect(size == quadHD)
    }

    @Test
    func filteredSizeWhenTheSourceIsEmptyThenIsEmpty() {
        // Given
        let request = makeRequest(isUpscaling: true)

        // When
        let size = request.filteredSize(source: .zero)

        // Then
        #expect(size == .zero)
    }

    @Test(arguments: [(false, Float(0), false), (true, 0, true), (false, 0.3, true)])
    func isFilteringThenFollowsTheFiltersAndSharpening(
        isDeblocking: Bool,
        sharpening: Float,
        isFiltering: Bool
    ) {
        // Given / When
        var request = makeRequest(isUpscaling: true, sharpening: sharpening)
        request.isDeblocking = isDeblocking

        // Then
        #expect(request.isFiltering == isFiltering)
    }
}

private extension EnhancementRequestTests {
    var quadHD: CGSize {
        CGSize(width: 2560, height: 1440)
    }

    func makeRequest(
        isUpscaling: Bool,
        sharpening: Float = 0,
        drawableSize: CGSize = CGSize(width: 7680, height: 4320)
    ) -> EnhancementRequest {
        .init(
            isUpscaling: isUpscaling,
            sharpening: sharpening,
            fit: .fit,
            isToneMappingHDR: false,
            drawableSize: drawableSize
        )
    }
}
