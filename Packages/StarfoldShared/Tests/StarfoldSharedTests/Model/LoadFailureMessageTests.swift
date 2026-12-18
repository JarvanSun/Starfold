//
//  LoadFailureMessageTests.swift
//  StarfoldSharedTests
//
//  Created on 2026/12/10.
//

import Foundation
import Testing
import XboxKit

@testable import StarfoldShared

struct LoadFailureMessageTests {
    @Test(
        arguments: [
            URLError.Code.notConnectedToInternet,
            .networkConnectionLost,
            .dataNotAllowed,
            .internationalRoamingOff,
        ]
    )
    func initWhenTheDeviceCannotUseTheNetworkThenSaysItIsOffline(code: URLError.Code) {
        // Given
        let error = URLError(code)

        // When
        let message = LoadFailureMessage(error: error)

        // Then
        #expect(message.text == String(localized: "load.failure.offline", bundle: .module))
    }

    @Test(
        arguments: [
            URLError.Code.timedOut,
            .cannotFindHost,
            .cannotConnectToHost,
            .dnsLookupFailed,
        ]
    )
    func initWhenXboxIsUnreachableThenExplainsTheFailure(code: URLError.Code) {
        // Given
        let error = URLError(code)

        // When
        let message = LoadFailureMessage(error: error)

        // Then
        #expect(message.text == String(localized: "load.failure.unreachable", bundle: .module))
    }

    @Test(arguments: [429, 500, 503, 599])
    func initWhenXboxIsThrottledOrReturnsAServerErrorThenSuggestsTryingLater(statusCode: Int) {
        // Given
        let error = XboxHTTPError.dummy(statusCode: statusCode)

        // When
        let message = LoadFailureMessage(error: error)

        // Then
        #expect(
            message.text == String(localized: "load.failure.serviceUnavailable", bundle: .module)
        )
    }

    @Test(arguments: [400, 428, 430, 499, 600])
    func initWhenAnHTTPErrorIsUnrecognizedThenKeepsItsDetail(statusCode: Int) {
        // Given
        let error = XboxHTTPError.dummy(statusCode: statusCode)

        // When
        let message = LoadFailureMessage(error: error)

        // Then
        #expect(message.text == error.localizedDescription)
    }

    @Test
    func initWhenTheURLErrorIsUnrecognizedThenKeepsItsDetail() {
        // Given
        let error = URLError(.badServerResponse)

        // When
        let message = LoadFailureMessage(error: error)

        // Then
        #expect(message.text == error.localizedDescription)
    }
}
