//
//  StreamSettings.swift
//  StarfoldShared
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StreamKit

struct StreamSettings: Equatable {
    var controllerMode: RemoteControllerMode = .standard
    let choice: QualityChoice
    let maxBitrateMbps: Int
    let idleKeepAliveLimit: Duration?

    var maxBitrateKbps: Int? {
        let kilobitsPerMegabit = 1000

        return maxBitrateMbps > 0 ? maxBitrateMbps * kilobitsPerMegabit : nil
    }

    init(target: StreamTarget, preferences: Preferences) {
        #if os(macOS)
        if case .console = target { controllerMode = preferences.remoteControllerMode }
        #endif
        choice =
            switch target {
            case .console: preferences.consoleQuality
            case .cloud: preferences.cloudQuality
            }
        maxBitrateMbps = preferences.maxBitrateMbps
        idleKeepAliveLimit =
            switch target {
            case .console: preferences.consoleIdleKeepAlive.limit
            case .cloud: nil
            }
    }
}
