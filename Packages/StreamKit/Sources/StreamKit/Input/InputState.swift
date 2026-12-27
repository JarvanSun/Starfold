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

    private var gamepadsEnabled = true
    private var gamepadStates: [UInt8: GamepadState] = [:]
    private var latchedButtons: [UInt8: GamepadButtons] = [:]
    private var lastSent: [UInt8: (state: GamepadState, at: Double)] = [:]
    private var knownPads: Set<UInt8> = []
    private var pulses: [Pulse] = []
    private var frameTimings: [FrameTimingRecord] = []
    private var onChange: (@Sendable () -> Void)?
    private var idleKeepAlive = IdleKeepAlive(limit: nil, startingAt: .now)

    init(heartbeatMs: Double = 50) {
        self.heartbeatMs = heartbeatMs
    }

    func startIdleKeepAlive(limit: Duration?, at time: ContinuousClock.Instant = .now) {
        lock.withLock { idleKeepAlive = .init(limit: limit, startingAt: time) }
    }

    func answerIdleWarning(at time: ContinuousClock.Instant = .now) -> Bool {
        lock.withLock { idleKeepAlive.answerWarning(at: time) }
    }

    func setChangeHandler(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { onChange = handler }
    }

    func disableGamepads() {
        lock.withLock {
            gamepadsEnabled = false
            gamepadStates.removeAll()
            latchedButtons.removeAll()
            pulses.removeAll()
            knownPads.removeAll()
            lastSent.removeAll()
        }
    }

    func setGamepad(_ index: UInt8, state: GamepadState?, at time: ContinuousClock.Instant = .now) {
        update {
            guard gamepadsEnabled else { return false }
            let previous = gamepadStates[index]
            let hasChanged = previous != state

            switch state {
            case let state?:
                let newlyPressed = state.buttons.subtracting(previous?.buttons ?? [])
                latchedButtons[index, default: []].formUnion(newlyPressed)
                idleKeepAlive.record(state, replacing: previous, at: time)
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
            guard gamepadsEnabled else { return false }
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
            snapshot.report.frames = frameTimings
            frameTimings.removeAll(keepingCapacity: true)
            guard gamepadsEnabled else { return snapshot }

            var effective = effectivePads()
            idleKeepAlive.apply(to: &effective, at: time)
            let current = Set(effective.keys)
            snapshot.addedPads = current.subtracting(knownPads).sorted()
            snapshot.removedPads = knownPads.subtracting(current).sorted()
            knownPads = current

            for index in snapshot.removedPads {
                lastSent[index] = nil
            }

            snapshot.report.gamepads = gamepadsToSend(effective, now: now)
            snapshot.report.gamepads += snapshot.removedPads.map { ($0, GamepadState()) }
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
