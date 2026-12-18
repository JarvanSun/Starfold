//
//  InputStateTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/11/12.
//

import Foundation
import Testing

@testable import StreamKit

struct InputStateTests {
    @Test
    func sleepingControllerKeepsSlotUntilExpiryAndCanReconnect() {
        let state = InputState()
        let start = ContinuousClock.now
        state.configureIdle(.fiveMinutes, at: start)
        state.setGamepad(0, state: GamepadState())
        _ = state.drain(now: 0, at: start)
        state.setGamepad(0, state: nil)
        let asleep = state.drain(now: 30000, at: start + .seconds(30))
        #expect(asleep.removedPads.isEmpty)
        #expect(asleep.report.gamepads.first?.state.leftStick.x == Float(4096) / 32767)
        let press = GamepadState(buttons: [.a])
        state.setGamepad(0, state: press, at: start + .milliseconds(30005))
        let resumed = state.drain(now: 30005, at: start + .milliseconds(30005))
        #expect(resumed.addedPads.isEmpty)
        #expect(resumed.report.gamepads.first?.state == press)
        state.setGamepad(0, state: nil)
        let expired = state.drain(now: 340000, at: start + .seconds(340))
        #expect(expired.removedPads == [0])
    }

    @Test
    func consolePulseUsesWireAxisAndReturnsToNeutral() throws {
        let state = InputState()
        let start = ContinuousClock.now
        state.setGamepad(0, state: GamepadState())
        state.configureIdle(.fiveMinutes, at: start)
        let before = state.drain(now: 0, at: start + .seconds(29))
        #expect(before.report.gamepads.first?.state.leftStick.x == 0)
        let pulse = state.drain(now: 1000, at: start + .seconds(30))
        let bytes = try #require(pulse.report.encoded(sequence: 1, timestamp: 1000))
        #expect(bytes[18] == 0 && bytes[19] == 16)
        let center = state.drain(now: 1032, at: start + .milliseconds(30032))
        #expect(center.report.gamepads.first?.state.leftStick.x == 0)
        #expect(state.lastGamepadActivity == nil)
        #expect(state.keepsDisplayAwake(at: start + .seconds(299)))
        #expect(!state.keepsDisplayAwake(at: start + .seconds(300)))
        state.idleWarning()
        let expired = state.drain(now: 300000, at: start + .seconds(300))
        #expect(expired.report.gamepads.first?.state.leftStick.x == 0)
    }

    @Test
    func warningAcceleratesPulseAndRealInputWins() {
        let state = InputState()
        let start = ContinuousClock.now
        state.setGamepad(0, state: GamepadState())
        state.idleWarning()
        let off = state.drain(now: 0, at: start + .seconds(60))
        #expect(off.report.gamepads.first?.state.leftStick.x == 0)
        state.configureIdle(.tenMinutes, at: start)
        state.idleWarning()
        let pulse = state.drain(now: 100, at: start + .seconds(10))
        #expect(pulse.report.gamepads.first?.state.leftStick.x == Float(4096) / 32767)
        let held = GamepadState(leftStick: SIMD2(-1, 0))
        state.setGamepad(0, state: held, at: start + .milliseconds(10010))
        let real = state.drain(now: 110, at: start + .milliseconds(10010))
        #expect(real.report.gamepads.first?.state == held)
        let later = state.drain(now: 50000, at: start + .seconds(50))
        #expect(later.report.gamepads.first?.state == held)
    }

    @Test
    func idleActivityOnlyRecordsChangedControllerInput() {
        let state = InputState()
        let start = ContinuousClock.now
        state.setGamepad(0, state: GamepadState(leftStick: SIMD2(0.04, 0)), at: start)
        #expect(state.lastGamepadActivity == nil)

        let press = start + .seconds(1)
        let pressed = GamepadState(buttons: [.a])
        state.setGamepad(0, state: pressed, at: press)
        state.setGamepad(0, state: pressed, at: press + .seconds(1))
        _ = state.drain(now: 1000)
        #expect(state.lastGamepadActivity == press)

        let release = press + .seconds(2)
        state.setGamepad(0, state: GamepadState(), at: release)
        state.setGamepad(0, state: nil, at: release + .seconds(1))
        #expect(state.lastGamepadActivity == release)
    }

    @Test
    func drainWhenStateUnchangedThenResendsOnlyAfterHeartbeat() {
        // Given
        let state = InputState(heartbeatMs: 50)
        state.setGamepad(0, state: GamepadState(buttons: [.a]))

        // When
        let first = state.drain(now: 0)
        let beforeHeartbeat = state.drain(now: 20)
        let afterHeartbeat = state.drain(now: 60)

        // Then
        #expect(first.report.gamepads.count == 1)
        #expect(beforeHeartbeat.report.gamepads.isEmpty)
        #expect(afterHeartbeat.report.gamepads.count == 1)
    }

    @Test

    func drainWhenPadDisconnectedThenReportsItRemovedWithOneNeutralRecord() {
        // Given
        let state = InputState()
        state.setGamepad(1, state: GamepadState(buttons: [.b]))
        let connected = state.drain(now: 0)

        // When
        state.setGamepad(1, state: nil)
        let snapshot = state.drain(now: 10)

        // Then
        #expect(connected.addedPads == [1])
        #expect(snapshot.removedPads == [1])
        #expect(snapshot.report.gamepads.count == 1)
        #expect(snapshot.report.gamepads[0].state == GamepadState())
    }

    @Test

    func drainWhenTapShorterThanOneSampleThenSendsItOnceThenReleases() {
        // Given
        let state = InputState()
        state.setGamepad(0, state: GamepadState())
        state.drain(now: 0)

        // When
        state.setGamepad(0, state: GamepadState(buttons: [.a]))
        state.setGamepad(0, state: GamepadState())
        let tapped = state.drain(now: 8)
        let released = state.drain(now: 16)

        // Then
        #expect(tapped.report.gamepads.first?.state.buttons == [.a])
        #expect(released.report.gamepads.first?.state.buttons == [])
    }

    @Test

    func pulseWhenNoControllerAttachedThenHoldsTheNexusButton() {
        // Given
        let state = InputState()

        // When
        state.pulse(.nexus, on: 0, duration: 10)

        // Then
        #expect(state.drain(now: 0).report.gamepads.first?.state.buttons.contains(.nexus) == true)
    }
}
