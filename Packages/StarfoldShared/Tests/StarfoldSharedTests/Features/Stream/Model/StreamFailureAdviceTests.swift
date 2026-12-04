//
//  StreamFailureAdviceTests.swift
//  StarfoldSharedTests
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StreamKit
import Testing

@testable import StarfoldShared

@MainActor
struct StreamFailureAdviceTests {
    let livingRoom: StreamTarget = .console(id: "X", name: "Living room")
    let starfall: StreamTarget = .cloud(titleID: "STARFALL", name: "Starfall")

    @Test(arguments: [
        ("WNSError: WaitingForServerToRegister", StreamFailureAdvice.consoleOffline),
        ("The user has disabled streaming on this console", .remotePlayOff),
        (
            "CommandProxyError: xHome : NotFound : NotFound : State ServerStartStreamingV2CommandSent",
            .consoleStillClosingLastStream
        ),
        (
            #"HTTP 409 from weu.core.gssv-play-prod.xboxlive.com: {"code":"DuplicateSessionRequest","statusCode":409}"#,
            .gameStillStarting
        ),
        (
            "WebRTC: Could not create the peer connection",
            .unrecognized("WebRTC: Could not create the peer connection")
        ),
        ("SomethingNew", .unrecognized("SomethingNew")),
    ])
    func initWhenHostSendsMessageThenPicksMatchingAdvice(
        message: String,
        expected: StreamFailureAdvice
    ) {
        #expect(StreamFailureAdvice(hostMessage: message, target: livingRoom) == expected)
    }

    @Test(arguments: [
        (
            "Timed out waiting for state",
            StreamFailureAdvice.consoleNotAnswering,
            StreamFailureAdvice.cloudNotReady
        ),
        ("HTTP 400", .unrecognized("HTTP 400"), .needsGamePass),
        ("Timed out waiting for the connection", .consoleConnectionFailed, .cloudConnectionFailed),
        ("WebRTC: ICE failed", .consoleConnectionFailed, .cloudConnectionFailed),
    ])
    func initWhenTheTargetMattersThenAdvisesConsoleAndCloudApart(
        message: String,
        console: StreamFailureAdvice,
        cloud: StreamFailureAdvice
    ) {
        #expect(StreamFailureAdvice(hostMessage: message, target: livingRoom) == console)
        #expect(StreamFailureAdvice(hostMessage: message, target: starfall) == cloud)
    }

    @Test
    func initFromEndReasonWhenFailedThenReadsTheHostMessage() {
        #expect(
            StreamFailureAdvice(
                endReason: .failed("WaitingForServerToRegister"),
                target: livingRoom
            )
                == .consoleOffline
        )
    }

    @Test
    func initFromEndReasonWhenTheConnectionWasLostThenAdvisesCheckingTheNetwork() {
        #expect(
            StreamFailureAdvice(endReason: .connectionLost, target: livingRoom) == .networkDropped
        )
    }

    @Test
    func initFromEndReasonWhenTheStreamSimplyEndedThenHasNoAdvice() {
        #expect(StreamFailureAdvice(endReason: .userStopped, target: livingRoom) == nil)
        #expect(StreamFailureAdvice(endReason: .leftApp, target: livingRoom) == nil)
        #expect(StreamFailureAdvice(endReason: .hostEnded, target: livingRoom) == nil)
    }
}
