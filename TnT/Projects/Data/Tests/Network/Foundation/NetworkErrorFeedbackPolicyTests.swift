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
    func test_unauthorized_hidesProgressAndShowsSessionExpired() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .unauthorized(message: "세션 만료")
        )

        XCTAssertEqual(
            events,
            [
                .hideProgress,
                .showSessionExpired
            ]
        )
    }

    func test_unauthorized_whenSessionExpiredSuppressed_hidesProgressOnly() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .unauthorized(message: "세션 만료"),
            unauthorizedPolicy: .suppressGlobalSessionExpired
        )

        XCTAssertEqual(
            events,
            [
                .hideProgress
            ]
        )
    }

    func test_notFound_hidesProgressAndShowsServerMessage() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .notFound(message: "대상을 찾지 못했어요")
        )

        XCTAssertEqual(
            events,
            [
                .hideProgress,
                .showToast(message: "대상을 찾지 못했어요")
            ]
        )
    }

    func test_unknown_hidesProgressAndShowsDefaultToast() {
        let events: [NetworkFeedbackEvent] = NetworkErrorFeedbackPolicy.events(
            for: .unknown(statusCode: nil, message: nil)
        )

        XCTAssertEqual(
            events,
            [
                .hideProgress,
                .showToast(message: "서버 요청에 실패했어요")
            ]
        )
    }
}
