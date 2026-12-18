//
//  ConsoleIdleKeepAlivePresentation.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/12/18.
//

import Foundation
import StarfoldShared

extension ConsoleIdleKeepAlive {
    var title: LocalizedStringResource {
        switch self {
        case .off: .init("settings.consoleIdleKeepAlive.system")
        default: .init("settings.consoleIdleKeepAlive.minutes \(minutes)")
        }
    }
}
