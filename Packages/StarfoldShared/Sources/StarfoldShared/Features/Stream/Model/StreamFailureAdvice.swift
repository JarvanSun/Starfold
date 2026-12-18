//
//  StreamFailureAdvice.swift
//  StarfoldShared
//
//  Created by Jiawen Sun on 2026/11/12.
//

import Foundation
import StreamKit

public enum StreamFailureAdvice: Equatable {
    case consoleOffline
    case remotePlayOff
    case consoleStillClosingLastStream
    case consoleNotAnswering
    case cloudNotReady
    case gameStillStarting
    case needsGamePass
    case consoleConnectionFailed
    case cloudConnectionFailed
    case networkDropped
    case unrecognized(String)

    public init(hostMessage message: String, target: StreamTarget) {
        let isStartedTooSoon =
            message.contains("ServerStartStreaming") && message.contains("NotFound")
        let isConnectionFailure = ["Timed out waiting for the connection", "WebRTC: ICE failed"]
            .contains(message)

        switch (message, target) {
        case _ where message.contains("WaitingForServerToRegister"): self = .consoleOffline
        case _ where message.localizedCaseInsensitiveContains("disabled streaming"):
            self = .remotePlayOff
        case _ where isStartedTooSoon: self = .consoleStillClosingLastStream
        case ("Timed out waiting for state", .console): self = .consoleNotAnswering
        case ("Timed out waiting for state", .cloud): self = .cloudNotReady
        case _ where message.contains("DuplicateSessionRequest"): self = .gameStillStarting
        case (_, .cloud) where message.contains("HTTP 400"): self = .needsGamePass
        case (_, .console) where isConnectionFailure: self = .consoleConnectionFailed
        case (_, .cloud) where isConnectionFailure: self = .cloudConnectionFailed
        default: self = .unrecognized(message)
        }
    }

    init?(endReason: StreamEndReason, target: StreamTarget) {
        switch endReason {
        case .failed(let message): self.init(hostMessage: message, target: target)
        case .connectionLost: self = .networkDropped
        case .userStopped, .leftApp, .hostEnded: return nil
        }
    }
}
