//
//  StreamOptions.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/11/12.
//

import Foundation
import XboxKit

public enum RemoteControllerMode: String, Sendable {
    case standard
    case displayOnly
}

public struct StreamOptions: Sendable, Equatable {
    var controllerMode: RemoteControllerMode
    var quality: StreamQuality
    var isResolutionFixed: Bool
    var maxBitrateKbps: Int?
    var gameLocale: String
    var stunServers: [String]
    var clientAppInstallID: UUID
    var touchCapabilities: TouchCapabilities?
    var idleKeepAliveLimit: Duration?

    public init(
        quality: StreamQuality = .high,
        isResolutionFixed: Bool,
        maxBitrateKbps: Int? = nil,
        gameLocale: String = "en-US",
        stunServers: [String] = ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"],
        clientAppInstallID: UUID,
        touchCapabilities: TouchCapabilities? = nil,
        idleKeepAliveLimit: Duration? = nil,
        controllerMode: RemoteControllerMode = .standard
    ) {
        self.controllerMode = controllerMode
        self.quality = quality
        self.isResolutionFixed = isResolutionFixed
        self.maxBitrateKbps = maxBitrateKbps
        self.gameLocale = gameLocale
        self.stunServers = stunServers
        self.clientAppInstallID = clientAppInstallID
        self.touchCapabilities = touchCapabilities
        self.idleKeepAliveLimit = idleKeepAliveLimit
    }
}
