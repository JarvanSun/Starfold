//
//  FrameGenerationBackoff.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/12/19.
//

#if os(macOS)
import QuartzCore

struct FrameGenerationBackoff {
    private var consecutiveMisses = 0
    private var retryAt: CFTimeInterval?

    func isActive(at time: CFTimeInterval) -> Bool {
        retryAt.map { time < $0 } ?? false
    }

    mutating func recordMiss(at time: CFTimeInterval) -> Bool {
        let missLimit = 6
        let retryDelay: CFTimeInterval = 5

        consecutiveMisses += 1
        guard consecutiveMisses == missLimit else { return false }

        retryAt = time + retryDelay
        consecutiveMisses = 0

        return true
    }

    mutating func forgetMisses() {
        consecutiveMisses = 0
    }
}
#endif
