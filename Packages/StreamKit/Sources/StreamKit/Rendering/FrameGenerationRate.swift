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

    func addedDelay(availableLead: CFTimeInterval) -> CFTimeInterval {
        min(maximumAddedDelay, max(0, neededLead - availableLead))
    }

    func interpolationTimeLimit(decoderArrival: CFTimeInterval) -> CFTimeInterval {
        switch self {
        case .sixtyFPS: CACurrentMediaTime() + interpolationBudget
        case .oneHundredTwentyFPS: decoderArrival + interpolationBudget
        }
    }

    private var maximumAddedDelay: CFTimeInterval {
        switch self {
        case .sixtyFPS: 0.032
        case .oneHundredTwentyFPS: 0.024
        }
    }

    private var neededLead: CFTimeInterval {
        switch self {
        case .sixtyFPS: 0.040
        case .oneHundredTwentyFPS: 0.032
        }
    }

    private var interpolationBudget: CFTimeInterval {
        switch self {
        case .sixtyFPS: 0.020
        case .oneHundredTwentyFPS: 0.016
        }
    }
}
#endif
