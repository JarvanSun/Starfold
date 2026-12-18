//
//  LumaGridTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/19.
//

#if os(macOS)
import CoreVideo
import Testing

@testable import StreamKit

struct LumaGridTests {
    @Test
    func differenceWhenThePictureRepeatsThenIsZero() throws {
        // Given
        let previous = try #require(LumaGrid(try makeBuffer(luma: 32)))
        let current = try #require(LumaGrid(try makeBuffer(luma: 32)))

        // When
        let difference = current.difference(from: previous)

        // Then
        #expect(difference.mean == 0)
        #expect(difference.strongestRegion == 0)
    }

    @Test
    func differenceWhenTheWholePictureChangesThenIsTheMeanChange() throws {
        // Given
        let previous = try #require(LumaGrid(try makeBuffer(luma: 32)))
        let current = try #require(LumaGrid(try makeBuffer(luma: 40)))

        // When
        let difference = current.difference(from: previous)

        // Then
        #expect(difference.mean == 8)
        #expect(difference.strongestRegion == 8)
    }

    @Test
    func differenceWhenOneCornerChangesThenTheStrongestRegionShowsIt() throws {
        // Given
        let previous = try #require(LumaGrid(try makeBuffer(luma: 32)))
        let current = try #require(LumaGrid(try makeBuffer(luma: 32, cornerLuma: 96)))

        // When
        let difference = current.difference(from: previous)

        // Then
        #expect(difference.mean == 1)
        #expect(difference.strongestRegion == 16)
    }
}

private extension LumaGridTests {
    func makeBuffer(luma: UInt8, cornerLuma: UInt8? = nil) throws -> CVPixelBuffer {
        let side = 32
        let cornerSide = 4
        var created: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil,
            side,
            side,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            nil,
            &created
        )
        try #require(status == kCVReturnSuccess)
        let buffer = try #require(created)
        try #require(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let address = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        address.initializeMemory(as: UInt8.self, repeating: luma, count: stride * side)
        if let cornerLuma {
            for row in 0..<cornerSide {
                (address + row * stride)
                    .initializeMemory(as: UInt8.self, repeating: cornerLuma, count: cornerSide)
            }
        }

        return buffer
    }
}
#endif
