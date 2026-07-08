//
//  ScreenUseCasePerformanceMeasurementTests.swift
//  PresentationTests
//
//  Created by 박민서 on 4/11/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Presentation

#if TNT_PERFORMANCE_VARIANTS
final class ScreenUseCasePerformanceMeasurementTests: XCTestCase {
    func test_configuration_acceptsCompleteDietAutomationIdentity() throws {
        let sut: ScreenUseCasePerformanceConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTScreenCachePerformanceScreen", "diet-reentry",
                "-TNTScreenCachePerformanceVariant", "cache-bypass",
                "-TNTScreenCachePerformanceDate", "2026-04-07",
                "-TNTScreenCachePerformanceDietID", "101",
                "-TNTAutomateScreenCachePerformance"
            ],
            environment: [:]
        )

        XCTAssertEqual(sut.screen, .dietReentry)
        XCTAssertEqual(sut.variant, .cacheBypass)
        XCTAssertEqual(sut.dietID, 101)
        XCTAssertTrue(sut.shouldAutomate)
        XCTAssertTrue(sut.shouldResetImageCaches)
        XCTAssertTrue(sut.shouldBypassCacheRead)
        XCTAssertEqual(
            Calendar.current.dateComponents(
                [.year, .month, .day],
                from: try XCTUnwrap(sut.measurementDate)
            ),
            DateComponents(year: 2026, month: 4, day: 7)
        )
    }

    func test_configuration_rejectsDietScenarioWithoutDietIdentity() {
        let sut: ScreenUseCasePerformanceConfiguration = .init(
            arguments: ["TnTApp"],
            environment: [
                "TNT_SCREEN_CACHE_PERFORMANCE_SCREEN": "diet-reentry",
                "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT": "cache-enabled",
                "TNT_SCREEN_CACHE_PERFORMANCE_DATE": "2026-04-07",
                "TNT_AUTOMATE_SCREEN_CACHE_PERFORMANCE": "1"
            ]
        )

        XCTAssertFalse(sut.isEnabled)
        XCTAssertFalse(sut.shouldAutomate)
    }

    func test_configuration_acceptsManualDietRecordingIdentity() {
        let sut: ScreenUseCasePerformanceConfiguration = .init(
            arguments: ["TnTApp"],
            environment: [
                "TNT_SCREEN_CACHE_PERFORMANCE_SCREEN": "diet-reentry",
                "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT": "cache-enabled",
                "TNT_SCREEN_CACHE_PERFORMANCE_DATE": "2026-04-07",
                "TNT_SCREEN_CACHE_PERFORMANCE_DIET_ID": "101",
                "TNT_MANUAL_SCREEN_CACHE_RECORDING": "1"
            ]
        )

        XCTAssertTrue(sut.isEnabled)
        XCTAssertFalse(sut.shouldAutomate)
        XCTAssertTrue(sut.shouldRecordManually)
        XCTAssertTrue(sut.shouldResetImageCaches)
        XCTAssertFalse(sut.shouldBypassCacheRead)
    }

    func test_configuration_rejectsConflictingAutomationAndManualRecordingModes() {
        let sut: ScreenUseCasePerformanceConfiguration = .init(
            arguments: ["TnTApp", "-TNTAutomateScreenCachePerformance"],
            environment: [
                "TNT_SCREEN_CACHE_PERFORMANCE_SCREEN": "diet-reentry",
                "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT": "cache-bypass",
                "TNT_SCREEN_CACHE_PERFORMANCE_DATE": "2026-04-07",
                "TNT_SCREEN_CACHE_PERFORMANCE_DIET_ID": "101",
                "TNT_MANUAL_SCREEN_CACHE_RECORDING": "1"
            ]
        )

        XCTAssertFalse(sut.isEnabled)
        XCTAssertFalse(sut.shouldAutomate)
        XCTAssertFalse(sut.shouldRecordManually)
    }

    func test_configuration_rejectsManualRecordingForUnsupportedScreen() {
        let sut: ScreenUseCasePerformanceConfiguration = .init(
            arguments: ["TnTApp"],
            environment: [
                "TNT_SCREEN_CACHE_PERFORMANCE_SCREEN": "my-page-reentry",
                "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT": "cache-enabled",
                "TNT_SCREEN_CACHE_PERFORMANCE_DATE": "2026-04-07",
                "TNT_MANUAL_SCREEN_CACHE_RECORDING": "1"
            ]
        )

        XCTAssertFalse(sut.isEnabled)
        XCTAssertFalse(sut.shouldRecordManually)
    }

    func test_configuration_preservesPassiveMeasurementConfiguration() {
        let sut: ScreenUseCasePerformanceConfiguration = .init(
            arguments: ["TnTApp"],
            environment: [
                "TNT_SCREEN_CACHE_PERFORMANCE_SCREEN": "diet-reentry",
                "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT": "cache-bypass",
                "TNT_SCREEN_CACHE_PERFORMANCE_DATE": "2026-04-07",
                "TNT_SCREEN_CACHE_PERFORMANCE_DIET_ID": "101"
            ]
        )

        XCTAssertTrue(sut.isEnabled)
        XCTAssertFalse(sut.shouldAutomate)
        XCTAssertFalse(sut.shouldRecordManually)
        XCTAssertFalse(sut.shouldResetImageCaches)
        XCTAssertTrue(sut.shouldBypassCacheRead)
    }

    func test_screenCacheArguments_doNotEnableLegacyImageBaselineViewPath() {
        let arguments: [String] = [
            "TnTApp",
            "-TNTScreenCachePerformanceScreen", "my-page-reentry",
            "-TNTScreenCachePerformanceVariant", "cache-bypass",
            "-TNTScreenCachePerformanceDate", "2026-04-07",
            "-TNTAutomateScreenCachePerformance"
        ]

        let screenConfiguration: ScreenUseCasePerformanceConfiguration = .init(
            arguments: arguments,
            environment: [:]
        )
        let imageConfiguration: ImagePerformanceRuntimeConfiguration = .init(
            arguments: arguments,
            environment: [:]
        )

        XCTAssertTrue(screenConfiguration.shouldResetImageCaches)
        XCTAssertFalse(imageConfiguration.isEnabled)
        XCTAssertFalse(imageConfiguration.usesTraineeCurrentBaseline)
    }

    func test_dietAutomation_runsPrimeBarrierThenMeasuredJourney() {
        var sut: ScreenUseCasePerformanceAutomationState = .init(
            screen: .dietReentry,
            dietID: 101
        )

        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [])
        XCTAssertEqual(
            sut.consume(.homeContentReady(dietIDs: [101, 102])),
            [.openPrimeDiet(101)]
        )
        XCTAssertEqual(sut.consume(.dietAppeared), [])
        XCTAssertEqual(sut.consume(.dietContentReady), [])
        XCTAssertEqual(
            sut.consume(.dietImageTerminal(succeeded: true)),
            [.dismissPrimeDiet]
        )
        XCTAssertEqual(sut.consume(.dietDisappeared), [.selectMyPageBarrier])
        XCTAssertEqual(sut.consume(.myPageAppeared), [])
        XCTAssertEqual(sut.consume(.myPageContentReady), [])
        XCTAssertEqual(
            sut.consume(.myPageImageTerminal(succeeded: true)),
            [.beginMeasuredHomeReentry]
        )
        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [])
        XCTAssertEqual(
            sut.consume(.homeContentReady(dietIDs: [101])),
            [.beginMeasuredDietDetail(101)]
        )
        XCTAssertEqual(sut.consume(.dietAppeared), [])
        XCTAssertEqual(sut.consume(.dietContentReady), [.recordDomainReady])
        XCTAssertEqual(
            sut.consume(.dietImageTerminal(succeeded: true)),
            [
                .recordImageSuccessTerminal,
                .completeDiet(imageSucceeded: true)
            ]
        )
    }

    func test_myPageAutomation_runsPrimeAndHomeBarrierBeforeMeasuredReentry() {
        var sut: ScreenUseCasePerformanceAutomationState = .init(
            screen: .myPageReentry,
            dietID: nil
        )

        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeContentReady(dietIDs: [])), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [.selectMyPageBarrier])
        XCTAssertEqual(sut.consume(.myPageAppeared), [])
        XCTAssertEqual(sut.consume(.myPageImageTerminal(succeeded: true)), [])
        XCTAssertEqual(sut.consume(.myPageContentReady), [.selectHomeBarrier])
        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [])
        XCTAssertEqual(
            sut.consume(.homeContentReady(dietIDs: [])),
            [.beginMeasuredMyPageReentry]
        )
        XCTAssertEqual(sut.consume(.myPageAppeared), [])
        XCTAssertEqual(
            sut.consume(.myPageImageTerminal(succeeded: true)),
            [.recordImageSuccessTerminal]
        )
        XCTAssertEqual(
            sut.consume(.myPageContentReady),
            [
                .recordDomainReady,
                .completeMyPage(imageSucceeded: true)
            ]
        )
    }

    func test_measuredSemanticMarkers_areEmittedOnlyOnceForDuplicateEvents() {
        var sut: ScreenUseCasePerformanceAutomationState = .init(
            screen: .myPageReentry,
            dietID: nil
        )

        _ = sut.consume(.homeAppeared)
        _ = sut.consume(.homeContentReady(dietIDs: []))
        _ = sut.consume(.homeActiveDatesReady)
        _ = sut.consume(.myPageAppeared)
        _ = sut.consume(.myPageContentReady)
        _ = sut.consume(.myPageImageTerminal(succeeded: true))
        _ = sut.consume(.homeAppeared)
        _ = sut.consume(.homeContentReady(dietIDs: []))
        _ = sut.consume(.homeActiveDatesReady)
        _ = sut.consume(.myPageAppeared)

        XCTAssertEqual(sut.consume(.myPageContentReady), [.recordDomainReady])
        XCTAssertEqual(sut.consume(.myPageContentReady), [])
        XCTAssertEqual(
            sut.consume(.myPageImageTerminal(succeeded: true)),
            [
                .recordImageSuccessTerminal,
                .completeMyPage(imageSucceeded: true)
            ]
        )
        XCTAssertEqual(sut.consume(.myPageImageTerminal(succeeded: true)), [])
    }

    func test_myPageAutomation_ignoresPlaceholderFailureBeforeContentReady() {
        var sut: ScreenUseCasePerformanceAutomationState = .init(
            screen: .myPageReentry,
            dietID: nil
        )

        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeContentReady(dietIDs: [])), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [.selectMyPageBarrier])
        XCTAssertEqual(sut.consume(.myPageAppeared), [])
        XCTAssertEqual(sut.consume(.myPageImageTerminal(succeeded: false)), [])
        XCTAssertEqual(sut.consume(.myPageContentReady), [])
        XCTAssertEqual(
            sut.consume(.myPageImageTerminal(succeeded: true)),
            [.selectHomeBarrier]
        )
    }
}

extension ScreenUseCasePerformanceMeasurementTests {
    func test_manualDietRecording_waitsForPhysicalNavigationAndEmitsOnlyOperatorCues() {
        var sut: ScreenCacheManualState = .init(dietID: 101)

        XCTAssertEqual(sut.consume(.myPageAppeared), [])
        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [])
        XCTAssertEqual(
            sut.consume(.homeContentReady(dietIDs: [101, 102])),
            []
        )

        XCTAssertEqual(sut.consume(.myPageAppeared), [.prepareHomeReentry])
        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(
            sut.consume(.manualHomeReentryPrepared),
            [.homeReentryReady]
        )

        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [])
        XCTAssertEqual(
            sut.consume(.homeContentReady(dietIDs: [101])),
            [.prepareDietDetail]
        )

        XCTAssertEqual(sut.consume(.dietAppeared), [])
        XCTAssertEqual(sut.consume(.dietContentReady), [])
        XCTAssertEqual(
            sut.consume(.dietImageTerminal(succeeded: true)),
            [.completeDiet(imageSucceeded: true)]
        )
    }

    func test_manualDietRecording_doesNotPrepareWrongDietIdentity() {
        var sut: ScreenCacheManualState = .init(dietID: 101)

        XCTAssertEqual(sut.consume(.homeAppeared), [])
        XCTAssertEqual(sut.consume(.homeActiveDatesReady), [])
        XCTAssertEqual(
            sut.consume(.homeContentReady(dietIDs: [102])),
            []
        )
        XCTAssertEqual(sut.consume(.myPageAppeared), [])
    }
}
#endif
