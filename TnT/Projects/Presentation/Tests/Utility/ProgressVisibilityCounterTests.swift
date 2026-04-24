//
//  ProgressVisibilityCounterTests.swift
//  PresentationTests
//
//  Created by 박민서 on 4/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Presentation

final class ProgressVisibilityCounterTests: XCTestCase {
    func test_progressRemainsVisible_untilEveryOverlappingRequestFinishes() {
        var sut: ProgressVisibilityCounter = ProgressVisibilityCounter()

        XCTAssertTrue(sut.requestStarted())
        XCTAssertTrue(sut.requestStarted())
        XCTAssertTrue(sut.requestFinished())
        XCTAssertFalse(sut.requestFinished())
    }

    func test_extraCompletion_doesNotMakeFutureRequestInvisible() {
        var sut: ProgressVisibilityCounter = ProgressVisibilityCounter()

        XCTAssertFalse(sut.requestFinished())
        XCTAssertTrue(sut.requestStarted())
    }
}
