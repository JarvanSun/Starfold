//
//  LoadFailureMessage.swift
//  StarfoldShared
//
//  Created on 2026/12/10.
//

import Foundation
import XboxKit

enum LoadFailureMessage {
    case offline
    case unreachable
    case serviceUnavailable
    case unrecognized(String)

    init(error: Error) {
        if let httpError = error as? XboxHTTPError {
            let tooManyRequests = 429
            let serverErrorStatusCodes = 500...599
            let statusCode = httpError.statusCode
            let isUnavailable =
                statusCode == tooManyRequests || serverErrorStatusCodes.contains(statusCode)

            if isUnavailable {
                self = .serviceUnavailable
                return
            }
        }

        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
            .internationalRoamingOff:
            self = .offline
        case .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: self = .unreachable
        default: self = .unrecognized(error.localizedDescription)
        }
    }
}
