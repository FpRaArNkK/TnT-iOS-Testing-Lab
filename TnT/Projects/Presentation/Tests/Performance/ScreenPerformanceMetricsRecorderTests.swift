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

    #if TNT_PERFORMANCE_VARIANTS
    func test_imagePerformanceRuntimeConfiguration_prefersLaunchArgumentVariant() throws {
        let sut: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainer-home",
                "-TNTImagePerformanceVariant",
                "historical-baseline",
                "-TNTImagePerformanceDate",
                "2026-04-07",
                "-TNTResetImageCaches"
            ],
            environment: [
                "TNT_IMAGE_PERFORMANCE_SCREEN": "trainee-home",
                "TNT_IMAGE_PERFORMANCE_VARIANT": "current-baseline"
            ]
        )

        XCTAssertEqual(sut.screen, .trainerHome)
        XCTAssertEqual(sut.variant, .historicalBaseline)
        XCTAssertTrue(sut.usesTrainerHistoricalBaseline)
        XCTAssertTrue(sut.shouldResetImageCaches)
        XCTAssertEqual(
            Calendar.current.dateComponents([.year, .month, .day], from: try XCTUnwrap(sut.measurementDate)),
            DateComponents(year: 2026, month: 4, day: 7)
        )
    }

    func test_imagePerformanceRuntimeConfiguration_rejectsUnknownVariant() {
        let sut: ImagePerformanceRuntimeConfiguration = .init(
            arguments: ["TnTApp"],
            environment: [
                "TNT_IMAGE_PERFORMANCE_SCREEN": "trainer-home",
                "TNT_IMAGE_PERFORMANCE_VARIANT": "unknown",
                "TNT_IMAGE_PERFORMANCE_RESET_CACHES": "true"
            ]
        )

        XCTAssertFalse(sut.isEnabled)
        XCTAssertFalse(sut.shouldResetImageCaches)
    }

    func test_imagePerformanceScreen_requiresFixtureContractImageCounts() {
        XCTAssertEqual(ImagePerformanceScreen.trainerHome.requiredImageCount, 6)
        XCTAssertEqual(ImagePerformanceScreen.traineeHome.requiredImageCount, 3)
    }

    func test_imagePerformanceRuntimeConfiguration_rejectsVariantForWrongScreen() {
        let sut: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainee-home",
                "-TNTImagePerformanceVariant",
                "existing-candidate",
                "-TNTResetImageCaches"
            ],
            environment: [:]
        )

        XCTAssertFalse(sut.isEnabled)
        XCTAssertFalse(sut.shouldResetImageCaches)
    }

    func test_imagePerformanceRuntimeConfiguration_acceptsTraineeCandidate() {
        let sut: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainee-home",
                "-TNTImagePerformanceVariant",
                "new-candidate"
            ],
            environment: [:]
        )

        XCTAssertEqual(sut.screen, .traineeHome)
        XCTAssertEqual(sut.variant, .newCandidate)
        XCTAssertFalse(sut.usesTraineeCurrentBaseline)
    }

    func test_imagePerformanceRuntimeConfiguration_acceptsCacheVariantsForBothScreens() {
        let trainerBypass: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainer-home",
                "-TNTImagePerformanceVariant",
                "cache-bypass"
            ],
            environment: [:]
        )
        let traineeEnabled: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainee-home",
                "-TNTImagePerformanceVariant",
                "cache-enabled"
            ],
            environment: [:]
        )

        XCTAssertEqual(trainerBypass.variant, .cacheBypass)
        XCTAssertTrue(trainerBypass.shouldBypassCacheRead)
        XCTAssertFalse(trainerBypass.usesTrainerHistoricalBaseline)
        XCTAssertEqual(traineeEnabled.variant, .cacheEnabled)
        XCTAssertFalse(traineeEnabled.shouldBypassCacheRead)
        XCTAssertFalse(traineeEnabled.usesTraineeCurrentBaseline)
    }

    func test_imagePerformanceRuntimeConfiguration_rejectsInvalidMeasurementDate() {
        let sut: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainer-home",
                "-TNTImagePerformanceVariant",
                "historical-baseline",
                "-TNTImagePerformanceDate",
                "2026-02-30"
            ],
            environment: [:]
        )

        XCTAssertFalse(sut.isEnabled)
        XCTAssertNil(sut.measurementDate)
    }

    func test_imagePerformanceRuntimeConfiguration_enablesMemoryAutomationForBothScreens() {
        let trainer: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainer-home",
                "-TNTImagePerformanceVariant",
                "existing-candidate",
                "-TNTAutomateImagePerformanceMemorySeries"
            ],
            environment: [:]
        )
        let trainee: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainee-home",
                "-TNTImagePerformanceVariant",
                "current-baseline",
                "-TNTAutomateImagePerformanceMemorySeries"
            ],
            environment: [:]
        )

        XCTAssertTrue(trainer.shouldAutomateMemorySeries)
        XCTAssertFalse(trainer.shouldAutomateResponsiveness)
        XCTAssertTrue(trainee.shouldAutomateMemorySeries)
        XCTAssertFalse(trainee.shouldAutomateResponsiveness)
    }

    func test_imagePerformanceRuntimeConfiguration_enablesResponsivenessAutomationForBothScreens() {
        let trainer: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainer-home",
                "-TNTImagePerformanceVariant",
                "historical-baseline",
                "-TNTAutomateImagePerformanceResponsiveness"
            ],
            environment: [:]
        )
        let trainee: ImagePerformanceRuntimeConfiguration = .init(
            arguments: [
                "TnTApp",
                "-TNTImagePerformanceScreen",
                "trainee-home",
                "-TNTImagePerformanceVariant",
                "current-baseline",
                "-TNTAutomateImagePerformanceResponsiveness"
            ],
            environment: [:]
        )

        XCTAssertTrue(trainer.shouldAutomateResponsiveness)
        XCTAssertTrue(trainee.shouldAutomateResponsiveness)
    }

    func test_imagePerformanceResponsivenessAutomationState_ignoresDuplicateTerminalUntilMeasuredReentryStarts() {
        var sut: ImagePerformanceResponsivenessAutomationState = .init()

        XCTAssertEqual(sut.consumeTerminal(), .reenterHome)
        XCTAssertNil(sut.consumeTerminal())
        XCTAssertEqual(sut.completedScenarioCount, 1)

        XCTAssertTrue(sut.beginMeasuredReentry())
        XCTAssertFalse(sut.beginMeasuredReentry())
        XCTAssertEqual(sut.consumeTerminal(), .measureScroll)
        XCTAssertNil(sut.consumeTerminal())
        XCTAssertEqual(sut.completedScenarioCount, 2)
    }

    func test_imagePerformanceMemoryAutomationState_acceptsPrimeAndSixOrderedReentries() {
        var sut: ImagePerformanceMemoryAutomationState = .init()

        let decisions: [ImagePerformanceMemoryAutomationDecision?] = (0...6).map {
            sut.consumeIdleSample(index: $0)
        }

        XCTAssertEqual(
            decisions,
            [.reenterHome, .reenterHome, .reenterHome, .reenterHome, .reenterHome, .reenterHome, .complete]
        )
        XCTAssertEqual(sut.acceptedSampleCount, 7)
    }

    func test_imagePerformanceMemoryAutomationState_ignoresDuplicateAndOutOfOrderSamples() {
        var sut: ImagePerformanceMemoryAutomationState = .init()

        XCTAssertEqual(sut.consumeIdleSample(index: 0), .reenterHome)
        XCTAssertNil(sut.consumeIdleSample(index: 0))
        XCTAssertNil(sut.consumeIdleSample(index: 2))
        XCTAssertEqual(sut.consumeIdleSample(index: 1), .reenterHome)
        XCTAssertEqual(sut.acceptedSampleCount, 2)
    }

    func test_imagePerformanceMemorySeriesTracker_recordsCurrentAndCumulativePeak() {
        var sut: ImagePerformanceMemorySeriesTracker = .init()

        let prime: ImagePerformanceMemorySample = sut.record(physicalFootprintBytes: 80)
        let primeIdle: ImagePerformanceMemorySample = sut.recordCheckpoint(
            index: prime.index,
            physicalFootprintBytes: 140
        )
        let firstReentry: ImagePerformanceMemorySample = sut.record(physicalFootprintBytes: 120)
        let secondReentry: ImagePerformanceMemorySample = sut.record(physicalFootprintBytes: 96)

        XCTAssertEqual(prime, .init(index: 0, physicalFootprintBytes: 80, peakPhysicalFootprintBytes: 80))
        XCTAssertEqual(primeIdle, .init(index: 0, physicalFootprintBytes: 140, peakPhysicalFootprintBytes: 140))
        XCTAssertEqual(firstReentry, .init(index: 1, physicalFootprintBytes: 120, peakPhysicalFootprintBytes: 140))
        XCTAssertEqual(secondReentry, .init(index: 2, physicalFootprintBytes: 96, peakPhysicalFootprintBytes: 140))
    }

    @MainActor
    func test_imagePerformanceScenarioRecorder_doesNotReuseTerminalRecordedBeforeScenarioStart() {
        let sut: ImagePerformanceScenarioRecorder = .init(configuredScreen: { .traineeHome })
        let resourceIDs: [String] = ["breakfast", "lunch", "dinner"]

        XCTAssertFalse(
            sut.recordTerminal(screen: .traineeHome, resourceID: resourceIDs[0], succeeded: true)
        )

        sut.beginScenario(screen: .traineeHome, resourceIDs: resourceIDs)

        XCTAssertFalse(
            sut.recordTerminal(screen: .traineeHome, resourceID: resourceIDs[1], succeeded: true)
        )
        XCTAssertFalse(
            sut.recordTerminal(screen: .traineeHome, resourceID: resourceIDs[2], succeeded: true)
        )
        XCTAssertTrue(
            sut.recordTerminal(screen: .traineeHome, resourceID: resourceIDs[0], succeeded: true)
        )
    }
    #endif
}
