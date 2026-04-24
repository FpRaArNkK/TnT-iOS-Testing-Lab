//
//  NetworkErrorFeedbackPolicyTests.swift
//  DataTests
//
//  Created by 박민서 on 11/22/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Data

final class NetworkErrorFeedbackPolicyTests: XCTestCase {
    func test_unauthorized_showsSessionExpired() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .unauthorized(message: "세션 만료")
        )

        XCTAssertEqual(
            events,
            [.showSessionExpired]
        )
    }

    func test_unauthorized_whenSessionExpiredSuppressed_emitsNoGlobalFeedback() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .unauthorized(message: "세션 만료"),
            unauthorizedPolicy: .suppressGlobalSessionExpired
        )

        XCTAssertTrue(events.isEmpty)
    }

    func test_notFound_showsServerMessage() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .notFound(message: "대상을 찾지 못했어요")
        )

        XCTAssertEqual(
            events,
            [.showToast(message: "대상을 찾지 못했어요")]
        )
    }

    func test_unknown_showsDefaultToast() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .unknown(statusCode: nil, message: nil)
        )

        XCTAssertEqual(
            events,
            [.showToast(message: "서버 요청에 실패했어요")]
        )
    }
}
