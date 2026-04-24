//
//  HomeContentLoadLog.swift
//  Presentation
//
//  Created by 박민서 on 4/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import OSLog

enum HomeContentLoadLog {
    private static let logger: Logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TnT",
        category: "HomeContentLoad"
    )

    static func failure(feature: String, operation: String, error: Error) {
        logger.error(
            "\(feature, privacy: .public) \(operation, privacy: .public) failed; error=\(String(reflecting: type(of: error)), privacy: .public)"
        )
    }
}
