//
//  FrameInterpolating.swift
//  StreamKit
//
//  Created on 2026/12/10.
//

#if os(macOS)
import QuartzCore

protocol FrameInterpolating: Sendable {
    func prepare(_ format: FrameInterpolator.Format, targetRate: FrameGenerationRate) -> Bool
    func generate(
        previous: DecodedFrame,
        current: DecodedFrame,
        enhancement: EnhancementRequest?,
        deadline: CFTimeInterval
    ) -> LastFrame?
    func release()
}
#endif
