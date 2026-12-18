//
//  IdleKeepAlive.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/12/18.
//

struct IdleKeepAlive {
    private let limit: Duration?
    private let slot: UInt8 = 0
    private let quietPeriod: Duration = .seconds(2)
    private let pulseInterval: Duration = .seconds(30)
    private let warningPulseInterval: Duration = .seconds(3)
    private let pulseLength: Duration = .milliseconds(32)
    private let pulseTilt: Float = 4096 / 32767

    private var idleSince: ContinuousClock.Instant
    private var lastPulse: ContinuousClock.Instant?
    private var isWarningPending = false

    init(limit: Duration?, startingAt time: ContinuousClock.Instant) {
        self.limit = limit
        idleSince = time
    }

    func isActive(at time: ContinuousClock.Instant) -> Bool {
        guard let limit else { return false }

        return idleSince.duration(to: time) < limit
    }

    mutating func record(
        _ state: GamepadState,
        replacing previous: GamepadState?,
        at time: ContinuousClock.Instant
    ) {
        let isActivity = state != previous && (state.isEngaged || previous?.isEngaged == true)
        guard isActivity else { return }

        idleSince = max(idleSince, time)
    }

    mutating func answerWarning(at time: ContinuousClock.Instant) -> Bool {
        guard isActive(at: time) else { return false }

        isWarningPending = true

        return true
    }

    mutating func apply(to pads: inout [UInt8: GamepadState], at time: ContinuousClock.Instant) {
        let isAnsweringWarning = isWarningPending
        isWarningPending = false
        guard isActive(at: time) else { return }

        var pad = pads[slot] ?? GamepadState()
        pads[slot] = pad

        let idle = idleSince.duration(to: time)
        let isQuiet = idle >= quietPeriod && pads.values.allSatisfy { !$0.isEngaged }
        guard isQuiet else { return }

        let sincePulse = lastPulse.map { $0.duration(to: time) } ?? pulseInterval
        let isPulseDue = idle >= pulseInterval && sincePulse >= pulseInterval
        let isWarningPulseDue = isAnsweringWarning && sincePulse >= warningPulseInterval

        if isPulseDue || isWarningPulseDue {
            lastPulse = time
        } else if sincePulse >= pulseLength {
            return
        }

        pad.leftStick.x = pulseTilt
        pad.mergedPhysicality = nil
        pads[slot] = pad
    }
}

private extension GamepadState {
    var isEngaged: Bool {
        let deadZone: Float = 0.15

        return !buttons.isEmpty
            || abs(leftStick.x) >= deadZone || abs(leftStick.y) >= deadZone
            || abs(rightStick.x) >= deadZone || abs(rightStick.y) >= deadZone
            || leftTrigger >= deadZone || rightTrigger >= deadZone
    }
}
