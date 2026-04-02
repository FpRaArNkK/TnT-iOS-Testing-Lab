//
//  ScreenPerformanceMetricsRecorderTests.swift
//  PresentationTests
//
//  Created by 박민서 on 3/26/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Presentation

final class ScreenPerformanceMetricsRecorderTests: XCTestCase {
    func test_mark_whenDisabled_doesNotResolveTimestampOrRecordEvent() {
        let sut: ScreenPerformanceMetricsRecorder = ScreenPerformanceMetricsRecorder(
            isEnabled: false,
            now: {
                XCTFail("Disabled metrics must not resolve a timestamp")
                return Date()
            },
            record: { _ in XCTFail("Disabled metrics must not record an event") }
        )

        sut.mark(screen: "trainer-home", marker: "appeared")
    }

    func test_traineeRecordImageLoadingPolicy_defaultsToCachedRemoteImage() {
        XCTAssertEqual(TraineeRecordImageLoadingPolicy.current, .cachedRemoteImage)
    }
}
