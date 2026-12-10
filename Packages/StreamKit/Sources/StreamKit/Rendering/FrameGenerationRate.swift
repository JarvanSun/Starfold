//
//  FrameGenerationRate.swift
//  StreamKit
//
//  Created on 2026/12/10.
//

#if os(macOS)
import QuartzCore

enum FrameGenerationRate: Sendable {
    case sixtyFPS
    case oneHundredTwentyFPS

    var processingSizeLimit: CGSize {
        switch self {
        case .sixtyFPS: CGSize(width: 1280, height: 720)
        case .oneHundredTwentyFPS: CGSize(width: 640, height: 360)
        }
    }

    func addedDelay(after pacingDelay: CFTimeInterval) -> CFTimeInterval {
        switch self {
        case .sixtyFPS: min(0.032, max(0, 0.040 - pacingDelay))
        case .oneHundredTwentyFPS: min(0.024, max(0, 0.032 - pacingDelay))
        }
    }

    func interpolationTimeLimit(decoderArrival: CFTimeInterval) -> CFTimeInterval {
        switch self {
        case .sixtyFPS: CACurrentMediaTime() + 0.020
        case .oneHundredTwentyFPS: decoderArrival + 0.016
        }
    }
}
#endif
