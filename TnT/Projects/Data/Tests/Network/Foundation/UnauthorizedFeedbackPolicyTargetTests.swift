//
//  UnauthorizedFeedbackPolicyTargetTests.swift
//  DataTests
//
//  Created by 박민서 on 12/3/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Data

final class UnauthorizedFeedbackPolicyTargetTests: XCTestCase {
    func test_sessionCheckTarget_suppressesGlobalSessionExpiredFeedback() {
        XCTAssertEqual(
            UserTargetType.getSessionCheck.unauthorizedFeedbackPolicy,
            .suppressGlobalSessionExpired
        )
    }
}
