//
//  ProgressIndicatorInterceptorTests.swift
//  DataTests
//
//  Created by 박민서 on 11/26/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data

final class ProgressIndicatorInterceptorTests: XCTestCase {
    func test_adapt_sendsShowProgressEvent() async throws {
        let recorder: FeedbackRecorder = FeedbackRecorder()
        let interceptor: ProgressIndicatorInterceptor = ProgressIndicatorInterceptor(
            feedbackClient: .init(send: { event in recorder.events.append(event) })
        )
        let request: URLRequest = URLRequest(url: try XCTUnwrap(URL(string: "https://example.com")))

        let adaptedRequest: URLRequest = try await interceptor.adapt(request: request)

        XCTAssertEqual(adaptedRequest.url, request.url)
        XCTAssertEqual(recorder.events, [.showProgress])
    }

    func test_validate_sendsHideProgressEvent() async throws {
        let recorder: FeedbackRecorder = FeedbackRecorder()
        let interceptor: ProgressIndicatorInterceptor = ProgressIndicatorInterceptor(
            feedbackClient: .init(send: { event in recorder.events.append(event) })
        )
        let response: HTTPURLResponse = try XCTUnwrap(
            HTTPURLResponse(
                url: try XCTUnwrap(URL(string: "https://example.com")),
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )
        )

        try await interceptor.validate(response: response, data: Data())

        XCTAssertEqual(recorder.events, [.hideProgress])
    }
}

private final class FeedbackRecorder {
    var events: [NetworkFeedbackEvent] = []
}
