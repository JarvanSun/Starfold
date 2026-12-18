//
//  ConsoleIdleKeepAlive.swift
//  StreamKit
//

public enum ConsoleIdleKeepAlive: Int, CaseIterable, Sendable {
    case system = 0
    case fiveMinutes = 5
    case tenMinutes = 10
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case sixtyMinutes = 60
    case twoHours = 120

    func allowsKeepAlive(idleFor duration: Duration) -> Bool {
        self != .system && duration < .seconds(rawValue * 60)
    }
}
