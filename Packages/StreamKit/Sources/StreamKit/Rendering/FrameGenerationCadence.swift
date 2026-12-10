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
        case holdRepeat
        case replaceRepeat
    }

    private enum Change: Equatable {
        case repeatPicture
        case motion
        case uncertain
    }

    private var lastTimestamp: UInt32?
    private var thirtyFPSIntervals = 0
    private var alternatingIntervals = 0
    private var lastChange = Change.uncertain

    mutating func observe(timestamp: UInt32, difference: Double?) -> Action {
        defer { lastTimestamp = timestamp }

        guard let lastTimestamp, let difference else {
            resetIntervals()

            return .original
        }

        // Xbox video uses a 90 kHz RTP clock. Subtraction handles wraparound.
        let ticks = timestamp &- lastTimestamp
        let isCut = difference >= 48
        if (2_700...3_300).contains(ticks), !isCut {
            alternatingIntervals = 0
            lastChange = .uncertain
            thirtyFPSIntervals = min(thirtyFPSIntervals + 1, 4)

            return thirtyFPSIntervals == 4 ? .thirtyFPS(hasMotion: difference >= 4) : .original
        }

        thirtyFPSIntervals = 0
        let change: Change =
            if (1_350...1_650).contains(ticks), !isCut {
                difference <= 2 ? .repeatPicture : difference >= 4 ? .motion : .uncertain
            } else {
                .uncertain
            }

        defer { lastChange = change }
        guard change != .uncertain else {
            alternatingIntervals = 0

            return .original
        }

        if lastChange == .uncertain || lastChange == change {
            alternatingIntervals = 1
        } else {
            alternatingIntervals = min(alternatingIntervals + 1, 6)
        }

        guard alternatingIntervals == 6 else { return .original }

        return change == .repeatPicture ? .holdRepeat : .replaceRepeat
    }

    private mutating func resetIntervals() {
        thirtyFPSIntervals = 0
        alternatingIntervals = 0
        lastChange = .uncertain
    }
}
#endif
