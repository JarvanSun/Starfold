//
//  XboxHTTPErrorDummy.swift
//  StarfoldSharedTests
//
//  Created on 2026/12/10.
//

import Foundation
import XboxKit

extension XboxHTTPError {
    static func dummy(statusCode: Int) -> Self {
        .init(
            url: URL(string: "https://xbox.example")!,
            statusCode: statusCode,
            body: "Unexpected response",
            headers: [:]
        )
    }
}
