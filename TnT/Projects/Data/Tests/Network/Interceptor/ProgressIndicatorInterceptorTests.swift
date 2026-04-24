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
    func test_requestDidBegin_sendsShowProgressEvent() {
        let recorder: FeedbackRecorder = FeedbackRecorder()
        let interceptor: ProgressIndicatorInterceptor = ProgressIndicatorInterceptor(
            feedbackClient: .init(send: { event in recorder.events.append(event) })
        )
        interceptor.requestDidBegin()

        XCTAssertEqual(recorder.events, [.showProgress])
    }

    func test_requestDidFinish_sendsHideProgressEvent() {
        let recorder: FeedbackRecorder = FeedbackRecorder()
        let interceptor: ProgressIndicatorInterceptor = ProgressIndicatorInterceptor(
            feedbackClient: .init(send: { event in recorder.events.append(event) })
        )

        interceptor.requestDidFinish()

        XCTAssertEqual(recorder.events, [.hideProgress])
    }
}

private final class FeedbackRecorder {
    var events: [NetworkFeedbackEvent] = []
}
