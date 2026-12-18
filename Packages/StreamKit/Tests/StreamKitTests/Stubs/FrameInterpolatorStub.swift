//
//  FrameInterpolatorStub.swift
//  StreamKitTests
//
//  Created on 2026/12/10.
//

#if os(macOS)
import QuartzCore
import os

@testable import StreamKit

struct FrameInterpolatorStub: FrameInterpolating {
    private let produceMidpoint: @Sendable () -> LastFrame?
    private let recordedAttempts = OSAllocatedUnfairLock(
        initialState: [(arrival: CFTimeInterval, deadline: CFTimeInterval)]()
    )

    private let recordedReleases = OSAllocatedUnfairLock(initialState: 0)

    var attempts: [(arrival: CFTimeInterval, deadline: CFTimeInterval)] {
        recordedAttempts.withLock { $0 }
    }

    var calls: Int { recordedAttempts.withLock { $0.count } }

    var releases: Int { recordedReleases.withLock { $0 } }

    init(produceMidpoint: @escaping @Sendable () -> LastFrame? = { nil }) {
        self.produceMidpoint = produceMidpoint
    }

    func prepare(_ format: FrameInterpolator.Format, targetRate: FrameGenerationRate) -> Bool {
        true
    }

    func generate(
        previous: DecodedFrame,
        current: DecodedFrame,
        enhancement: EnhancementRequest?,
        deadline: CFTimeInterval
    ) -> LastFrame? {
        recordedAttempts.withLock { $0.append((current.timing.arrival, deadline)) }

        return produceMidpoint()
    }

    func release() {
        recordedReleases.withLock { $0 += 1 }
    }
}
#endif
