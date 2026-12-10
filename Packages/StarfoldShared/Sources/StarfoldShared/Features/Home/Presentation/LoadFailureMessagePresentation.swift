//
//  LoadFailureMessagePresentation.swift
//  StarfoldShared
//
//  Created on 2026/12/10.
//

import Foundation

extension LoadFailureMessage {
    var text: String {
        switch self {
        case .offline: String(localized: "load.failure.offline", bundle: .module)
        case .unreachable: String(localized: "load.failure.unreachable", bundle: .module)
        case .serviceUnavailable:
            String(localized: "load.failure.serviceUnavailable", bundle: .module)
        case .unrecognized(let message): message
        }
    }
}
