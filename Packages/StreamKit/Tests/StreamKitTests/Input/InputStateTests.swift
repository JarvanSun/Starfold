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
    func cannotSendNeutralReportsWithoutRegistration() {
        let sender = InputSender(inputState: InputState(), clockOrigin: 0)
        let sent = sender.sendNeutralReport { _ in
            Issue.record("Unexpected neutral report")
            return true
        }
        #expect(!sent)
    }

    @Test
    func releaseSuppressesAllPadsButPreservesFrameReports() throws {
        let state = InputState()
        let start = ContinuousClock.now
        state.startIdleKeepAlive(limit: .seconds(300), at: start)
        state.setGamepad(1, state: GamepadState())
        state.drain(now: 0)
        state.setGamepad(1, state: nil)
        state.recordFrame(rtpTimestamp: 42, at: 1)
        state.disableGamepads()
        state.pulse(.nexus, on: 0, duration: 10)
        state.setGamepad(2, state: GamepadState())
        let snapshot = state.drain(now: 31_000, at: start + .seconds(31))
        #expect(snapshot.addedPads.isEmpty)
        #expect(snapshot.removedPads.isEmpty)
        #expect(snapshot.report.gamepads.isEmpty)
        let bytes = try #require(snapshot.report.encoded(sequence: 1, timestamp: 31_000))
        #expect(bytes[0] == 1)
        #expect(bytes[14] == 1)
        #expect(state.drain(now: 32_000).report.encoded(sequence: 2, timestamp: 32_000) == nil)
    }

    @Test
    func drainWhenTheControllerSleepsDuringIdleKeepAliveThenKeepsSlotZeroUntilTheLimit() {
        // Given
        let state = InputState()
        let start = ContinuousClock.now
        state.startIdleKeepAlive(limit: .seconds(300), at: start)
        state.setGamepad(0, state: GamepadState(), at: start)
        state.drain(now: 0, at: start)

        // When
        state.setGamepad(0, state: nil, at: start + .seconds(30))
        let asleep = state.drain(now: 30_000, at: start + .seconds(30))
        let expired = state.drain(now: 300_000, at: start + .seconds(300))

        // Then
        #expect(asleep.removedPads.isEmpty)
        #expect(expired.removedPads == [0])
    }

    @Test
    func drainWhenIdlePulseIsDueThenSendsLeftStickXOf4096() throws {
        // Given
        let state = InputState()
        let start = ContinuousClock.now
        state.startIdleKeepAlive(limit: .seconds(300), at: start)
        state.setGamepad(0, state: GamepadState(), at: start)

        // When
        let pulse = state.drain(now: 30_000, at: start + .seconds(30))

        // Then
        let bytes = try #require(pulse.report.encoded(sequence: 1, timestamp: 30_000))
        #expect(bytes[18] == 0x00)
        #expect(bytes[19] == 0x10)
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
