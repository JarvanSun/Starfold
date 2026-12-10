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
    private let count = OSAllocatedUnfairLock(initialState: 0)

    var calls: Int { count.withLock { $0 } }

    init(produceMidpoint: @escaping @Sendable () -> LastFrame? = { nil }) {
        self.produceMidpoint = produceMidpoint
    }

    func prepare(_ format: FrameInterpolator.Format) -> Bool {
        true
    }

    func generate(
        previous: DecodedFrame,
        current: DecodedFrame,
        enhancement: EnhancementRequest?,
        deadline: CFTimeInterval
    ) -> LastFrame? {
        count.withLock { $0 += 1 }

        return produceMidpoint()
    }
}
#endif
