//
//  FrameGenerationCadence.swift
//  StreamKit
//
//  Created on 2026/12/10.
//

#if os(macOS)
struct FrameGenerationCadence {
    enum Action: Equatable {
        case original
        case thirtyFPS(hasMotion: Bool)
        case sixtyFPS
        case holdRepeat
        case replaceRepeat
    }

    private enum Change: Equatable {
        case repeatPicture
        case motion
        case uncertain
    }

    private let thirtyFPSTicks: ClosedRange<UInt32> = 2_700...3_300
    private let sixtyFPSTicks: ClosedRange<UInt32> = 1_350...1_650
    private let cutDifference = 48.0
    private let motionDifference = 4.0
    private let regionalMotionDifference = 8.0
    private let repeatDifference = 2.0
    private let thirtyFPSConfirmations = 4
    private let sixtyFPSConfirmations = 6

    private var lastTimestamp: UInt32?
    private var thirtyFPSIntervals = 0
    private var alternatingIntervals = 0
    private var sixtyFPSMotionIntervals = 0
    private var lastChange = Change.uncertain

    mutating func observe(
        timestamp: UInt32,
        difference: Double?,
        strongestRegionDifference: Double = 0
    ) -> Action {
        defer { lastTimestamp = timestamp }

        guard let lastTimestamp, let difference else {
            resetIntervals()

            return .original
        }

        let ticks = timestamp &- lastTimestamp
        let isCut = difference >= cutDifference
        let hasMotion =
            difference >= motionDifference || strongestRegionDifference >= regionalMotionDifference
        if thirtyFPSTicks.contains(ticks), !isCut {
            alternatingIntervals = 0
            sixtyFPSMotionIntervals = 0
            lastChange = .uncertain
            thirtyFPSIntervals = min(thirtyFPSIntervals + 1, thirtyFPSConfirmations)

            return thirtyFPSIntervals == thirtyFPSConfirmations
                ? .thirtyFPS(hasMotion: hasMotion) : .original
        }

        thirtyFPSIntervals = 0
        let change: Change =
            if sixtyFPSTicks.contains(ticks), !isCut {
                if hasMotion {
                    .motion
                } else if difference <= repeatDifference {
                    .repeatPicture
                } else {
                    .uncertain
                }
            } else {
                .uncertain
            }

        defer { lastChange = change }
        sixtyFPSMotionIntervals =
            change == .motion ? min(sixtyFPSMotionIntervals + 1, sixtyFPSConfirmations) : 0
        guard change != .uncertain else {
            alternatingIntervals = 0

            return .original
        }

        if lastChange == .uncertain || lastChange == change {
            alternatingIntervals = 1
        } else {
            alternatingIntervals = min(alternatingIntervals + 1, sixtyFPSConfirmations)
        }

        if alternatingIntervals == sixtyFPSConfirmations {
            return change == .repeatPicture ? .holdRepeat : .replaceRepeat
        }

        return sixtyFPSMotionIntervals == sixtyFPSConfirmations ? .sixtyFPS : .original
    }

    private mutating func resetIntervals() {
        thirtyFPSIntervals = 0
        alternatingIntervals = 0
        sixtyFPSMotionIntervals = 0
        lastChange = .uncertain
    }
}
#endif
