//
//  LumaGrid.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/12/19.
//

#if os(macOS)
import CoreVideo

struct LumaGrid {
    struct Difference {
        let mean: Double
        let strongestRegion: Double
    }

    private static let side = 32

    private let samples: [UInt8]

    init?(_ buffer: CVPixelBuffer) {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            return nil
        }

        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }

        let side = Self.side
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let luma = address.assumingMemoryBound(to: UInt8.self)
        var samples: [UInt8] = []
        samples.reserveCapacity(side * side)
        for row in 0..<side {
            let offset = (row * height + height / 2) / side * stride
            for column in 0..<side {
                samples.append(luma[offset + (column * width + width / 2) / side])
            }
        }

        self.samples = samples
    }

    func difference(from previous: LumaGrid) -> Difference {
        let side = Self.side
        let regionWidth = 4
        let sampleContributionLimit = 16
        let regionsPerRow = side / regionWidth
        var regionalTotals = [Int](repeating: 0, count: regionsPerRow * regionsPerRow)
        var total = 0

        for row in 0..<side {
            let regionRowStart = row / regionWidth * regionsPerRow
            for column in 0..<side {
                let index = row * side + column
                let delta = abs(Int(samples[index]) - Int(previous.samples[index]))
                total += delta
                regionalTotals[regionRowStart + column / regionWidth] += min(
                    delta,
                    sampleContributionLimit
                )
            }
        }

        let strongestRegion = regionalTotals.max() ?? 0

        return Difference(
            mean: Double(total) / Double(samples.count),
            strongestRegion: Double(strongestRegion) / Double(regionWidth * regionWidth)
        )
    }
}
#endif
