//
//  InputState.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/09/28.
//

import Foundation
import QuartzCore

final class InputState: @unchecked Sendable {
    private struct Pulse {
        let button: GamepadButton
        let index: UInt8
        let until: Double
    }

    private let lock = NSLock()
    private let clockOrigin = CACurrentMediaTime()
    private let heartbeatMs: Double

    private var gamepadStates: [UInt8: GamepadState] = [:]
    private var latchedButtons: [UInt8: GamepadButtons] = [:]
    private var lastSent: [UInt8: (state: GamepadState, at: Double)] = [:]
    private var knownPads: Set<UInt8> = []
    private var pulses: [Pulse] = []
    private var frameTimings: [FrameTimingRecord] = []
    private var onChange: (@Sendable () -> Void)?
    private var lastActivity: ContinuousClock.Instant?

    private var idlePolicy = ConsoleIdleKeepAlive.system
    private var idleStart = ContinuousClock.now
    private var lastPulse: ContinuousClock.Instant?
    private var warningPending = false

    func configureIdle(_ policy: ConsoleIdleKeepAlive, at time: ContinuousClock.Instant = .now) {
        lock.withLock {
            idlePolicy = policy
            idleStart = time
            lastPulse = nil
            warningPending = false
        }
    }

    func idleWarning() {
        lock.withLock { warningPending = idlePolicy != .system }
    }

    func keepsDisplayAwake(at time: ContinuousClock.Instant = .now) -> Bool {
        lock.withLock { idlePolicy.allowsKeepAlive(idleFor: idleDuration(time)) }
    }

    private func idleDuration(_ time: ContinuousClock.Instant) -> Duration {
        max(idleStart, lastActivity ?? idleStart).duration(to: time)
    }

    // Kite's idle strategy (DRHATL95/kite, ui/src/lib/connection/keepalive.ts).
    // Overlay only on outbound snapshots. Never write to physical state or reset the idle clock.
    private func applyIdlePulse(
        _ pads: inout [UInt8: GamepadState],
        at time: ContinuousClock.Instant
    ) {
        let idle = idleDuration(time)
        let warning = warningPending
        warningPending = false
        guard idlePolicy.allowsKeepAlive(idleFor: idle) else { return }
        // Keep the already announced first slot available during Bluetooth sleep.
        var pad = pads[0] ?? GamepadState()
        if pads[0] == nil { pads[0] = pad }
        guard idle >= .seconds(2), pads.values.allSatisfy({ !$0.isActiveForIdleTimer }),
            abs(pad.leftStick.x) < 0.05, abs(pad.leftStick.y) < 0.05
        else { return }

        let elapsed = lastPulse.map { $0.duration(to: time) } ?? .seconds(30)
        if (idle >= .seconds(30) && elapsed >= .seconds(30)) || (warning && elapsed >= .seconds(3))
        {
            lastPulse = time
        } else if elapsed >= .milliseconds(32) {
            return
        }
        pad.leftStick.x = 4096.0 / 32767.0
        pad.mergedPhysicality = nil
        pads[0] = pad
    }

    var lastGamepadActivity: ContinuousClock.Instant? {
        lock.withLock { lastActivity }
    }

    init(heartbeatMs: Double = 50) {
        self.heartbeatMs = heartbeatMs
    }

    func setChangeHandler(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { onChange = handler }
    }

    func setGamepad(_ index: UInt8, state: GamepadState?, at time: ContinuousClock.Instant = .now) {
        update {
            let previous = gamepadStates[index]
            let hasChanged = previous != state

            switch state {
            case let state?:
                let newlyPressed = state.buttons.subtracting(previous?.buttons ?? [])
                latchedButtons[index, default: []].formUnion(newlyPressed)
                if hasChanged
                    && (state.isActiveForIdleTimer || previous?.isActiveForIdleTimer == true)
                {
                    lastActivity = max(lastActivity ?? time, time)
                }
            case nil:
                latchedButtons[index] = nil
            }

            gamepadStates[index] = state

            return hasChanged
        }
    }

    private func update(_ body: () -> Bool) {
        let notify = lock.withLock { body() ? onChange : nil }
        notify?()
    }

    func pulse(_ button: GamepadButton, on index: UInt8, duration: TimeInterval) {
        let until = (CACurrentMediaTime() - clockOrigin) * 1000 + duration * 1000
        update {
            pulses.append(.init(button: button, index: index, until: until))

            return true
        }
    }

    func recordFrame(rtpTimestamp: UInt32, at milliseconds: Double) {
        let time = UInt32(truncatingIfNeeded: Int64(milliseconds))
        let record = FrameTimingRecord(
            rtpTimestamp: rtpTimestamp,
            firstPacketArrival: time,
            submittedToDecoder: time,
            decoded: time,
            rendered: time
        )

        let maximumPendingFrames = 29

        lock.withLock {
            if frameTimings.count >= maximumPendingFrames {
                frameTimings.removeFirst()
            }

            frameTimings.append(record)
        }
    }

    @discardableResult
    func drain(now: Double, at time: ContinuousClock.Instant = .now) -> InputSnapshot {
        lock.withLock {
            var snapshot = InputSnapshot()
            var effective = effectivePads()
            if idlePolicy != .system { applyIdlePulse(&effective, at: time) }
            let current = Set(effective.keys)
            snapshot.addedPads = current.subtracting(knownPads).sorted()
            snapshot.removedPads = knownPads.subtracting(current).sorted()
            knownPads = current

            for index in snapshot.removedPads {
                lastSent[index] = nil
            }

            snapshot.report.gamepads = gamepadsToSend(effective, now: now)
            snapshot.report.gamepads += snapshot.removedPads.map { ($0, GamepadState()) }
            snapshot.report.frames = frameTimings
            frameTimings.removeAll(keepingCapacity: true)

            return snapshot
        }
    }

    private func effectivePads() -> [UInt8: GamepadState] {
        let pulseClock = (CACurrentMediaTime() - clockOrigin) * 1000
        pulses.removeAll { $0.until < pulseClock }

        var effective = gamepadStates

        for pulse in pulses {
            effective[pulse.index, default: GamepadState()].buttons.insert(pulse.button)
        }

        for (index, buttons) in latchedButtons where effective[index] != nil {
            effective[index]?.buttons.formUnion(buttons)
        }

        latchedButtons.removeAll(keepingCapacity: true)

        return effective
    }

    private func gamepadsToSend(_ effective: [UInt8: GamepadState], now: Double) -> [(
        index: UInt8, state: GamepadState
    )] {
        var gamepads: [(index: UInt8, state: GamepadState)] = []

        for (index, state) in effective.sorted(by: { $0.key < $1.key }) {
            if let last = lastSent[index], last.state == state, now - last.at < heartbeatMs {
                continue
            }

            gamepads.append((index, state))

            lastSent[index] = (state, now)
        }

        return gamepads
    }
}

private extension GamepadState {
    var isActiveForIdleTimer: Bool {
        let deadZone: Float = 0.15
        return !buttons.isEmpty
            || abs(leftStick.x) >= deadZone || abs(leftStick.y) >= deadZone
            || abs(rightStick.x) >= deadZone || abs(rightStick.y) >= deadZone
            || leftTrigger >= deadZone || rightTrigger >= deadZone
    }
}
