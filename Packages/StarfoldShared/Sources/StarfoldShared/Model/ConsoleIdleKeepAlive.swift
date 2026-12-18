//
//  ConsoleIdleKeepAlive.swift
//  StarfoldShared
//
//  Created by Jiawen Sun on 2026/12/18.
//

public enum ConsoleIdleKeepAlive: Int, CaseIterable {
    case off = 0
    case fiveMinutes = 5
    case tenMinutes = 10
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case sixtyMinutes = 60
    case twoHours = 120

    public var minutes: Int { rawValue }

    var limit: Duration? {
        let secondsPerMinute = 60

        return self == .off ? nil : .seconds(minutes * secondsPerMinute)
    }
}
