//
//  IdleKeepAliveTests.swift
//  StreamKitTests
//
//  Created by Jiawen Sun on 2026/12/18.
//

import Testing

@testable import StreamKit

struct IdleKeepAliveTests {
    @Test
    func isActiveWhenThereIsNoLimitThenIsFalse() {
        // Given
        let start = ContinuousClock.now

        // When
        let keepAlive = IdleKeepAlive(limit: nil, startingAt: start)

        // Then
        #expect(!keepAlive.isActive(at: start))
    }

    @Test(arguments: [(299, true), (300, false)])
    func isActiveThenHoldsUntilTheLimit(seconds: Int, isActive: Bool) {
        // Given
        let start = ContinuousClock.now

        // When
        let keepAlive = makeKeepAlive(startingAt: start)

        // Then
        #expect(keepAlive.isActive(at: start + .seconds(seconds)) == isActive)
    }

    @Test
    func recordWhenAButtonIsPressedThenRestartsTheIdleTime() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)

        // When
        keepAlive.record(.init(buttons: [.a]), replacing: .init(), at: start + .seconds(200))

        // Then
        #expect(keepAlive.isActive(at: start + .seconds(400)))
    }

    @Test
    func recordWhenAStickDriftsInsideTheDeadZoneThenKeepsTheIdleTime() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)

        // When
        let drifted = GamepadState(leftStick: SIMD2(0.1, 0))
        keepAlive.record(drifted, replacing: .init(), at: start + .seconds(200))

        // Then
        #expect(!keepAlive.isActive(at: start + .seconds(400)))
    }

    @Test
    func applyBeforeThePulseIntervalThenLeavesTheStickCentred() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)
        var pads: [UInt8: GamepadState] = [0: .init()]

        // When
        keepAlive.apply(to: &pads, at: start + .seconds(29))

        // Then
        #expect(pads[0]?.leftStick.x == 0)
    }

    @Test
    func applyWhenIdleForThePulseIntervalThenTiltsTheLeftStickForOnePulse() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)
        var pulse: [UInt8: GamepadState] = [0: .init()]
        var during: [UInt8: GamepadState] = [0: .init()]
        var after: [UInt8: GamepadState] = [0: .init()]

        // When
        keepAlive.apply(to: &pulse, at: start + .seconds(30))
        keepAlive.apply(to: &during, at: start + .milliseconds(30_016))
        keepAlive.apply(to: &after, at: start + .milliseconds(30_032))

        // Then
        #expect(pulse[0]?.leftStick.x ?? 0 > 0)
        #expect(during[0]?.leftStick.x ?? 0 > 0)
        #expect(after[0]?.leftStick.x == 0)
    }

    @Test
    func applyWhenAWarningIsAnsweredThenPulsesBeforeThePulseInterval() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)
        var pads: [UInt8: GamepadState] = [0: .init()]

        // When
        let isAnswered = keepAlive.answerWarning(at: start + .seconds(10))
        keepAlive.apply(to: &pads, at: start + .seconds(10))

        // Then
        #expect(isAnswered)
        #expect(pads[0]?.leftStick.x ?? 0 > 0)
    }

    @Test
    func answerWarningWhenTheLimitHasPassedThenIsFalse() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)

        // When
        let isAnswered = keepAlive.answerWarning(at: start + .seconds(300))

        // Then
        #expect(!isAnswered)
    }

    @Test
    func applyWhenTheControllerHasLeftThenKeepsSlotZeroUntilTheLimit() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)
        var during: [UInt8: GamepadState] = [:]
        var after: [UInt8: GamepadState] = [:]

        // When
        keepAlive.apply(to: &during, at: start + .seconds(299))
        keepAlive.apply(to: &after, at: start + .seconds(300))

        // Then
        #expect(during[0] != nil)
        #expect(after[0] == nil)
    }

    @Test
    func applyWhenAControllerIsHeldThenLeavesItsState() {
        // Given
        let start = ContinuousClock.now
        var keepAlive = makeKeepAlive(startingAt: start)
        let held = GamepadState(leftStick: SIMD2(-1, 0))
        var pads: [UInt8: GamepadState] = [0: held]

        // When
        keepAlive.apply(to: &pads, at: start + .seconds(30))

        // Then
        #expect(pads[0] == held)
    }
}

private extension IdleKeepAliveTests {
    func makeKeepAlive(startingAt start: ContinuousClock.Instant) -> IdleKeepAlive {
        .init(limit: .seconds(300), startingAt: start)
    }
}
