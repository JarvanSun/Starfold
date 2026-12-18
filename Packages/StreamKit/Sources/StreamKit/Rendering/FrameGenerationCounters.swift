//
//  FrameGenerationCounters.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/12/18.
//

#if os(macOS)
import CoreVideo
import QuartzCore

struct FrameGenerationCounters: Sendable {
    var real = 0
    var missed = 0
    var addedDelayMs = 0.0
    var outputIntervalMs = 0.0
    var inputIntervalMs = 0.0
    var lumaDifference = 0.0
    var pixelFormat: OSType = 0

    private(set) var generated = 0

    private var recentGenerated: [CFTimeInterval] = []
    private let rateWindow: CFTimeInterval = 1

    func generatedFramesPerSecond(at time: CFTimeInterval) -> Double {
        Double(recentGenerated.count { $0 > time - rateWindow })
    }

    mutating func recordGenerated(at time: CFTimeInterval) {
        generated += 1
        recentGenerated.removeAll { $0 <= time - rateWindow }
        recentGenerated.append(time)
    }

    mutating func takeInterval() -> FrameGenerationCounters {
        defer {
            real = 0
            generated = 0
            missed = 0
        }

        return self
    }
}
#endif
