//
//  ScreenUseCasePerformanceMeasurement.swift
//  Presentation
//
//  Created by 박민서 on 4/11/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

#if TNT_PERFORMANCE_VARIANTS
import os

enum ScreenUseCasePerformanceScreen: String, Sendable {
    case dietReentry = "diet-reentry"
    case myPageReentry = "my-page-reentry"
}

enum ScreenUseCasePerformanceVariant: String, Sendable {
    case cacheBypass = "cache-bypass"
    case cacheEnabled = "cache-enabled"
}

struct ScreenUseCasePerformanceConfiguration: Equatable, Sendable {
    private static let screenArgument: String = "-TNTScreenCachePerformanceScreen"
    private static let variantArgument: String = "-TNTScreenCachePerformanceVariant"
    private static let dateArgument: String = "-TNTScreenCachePerformanceDate"
    private static let dietIDArgument: String = "-TNTScreenCachePerformanceDietID"
    private static let automationArgument: String = "-TNTAutomateScreenCachePerformance"
    private static let manualRecordingArgument: String = "-TNTManualScreenCacheRecording"

    private static let screenEnvironment: String = "TNT_SCREEN_CACHE_PERFORMANCE_SCREEN"
    private static let variantEnvironment: String = "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT"
    private static let dateEnvironment: String = "TNT_SCREEN_CACHE_PERFORMANCE_DATE"
    private static let dietIDEnvironment: String = "TNT_SCREEN_CACHE_PERFORMANCE_DIET_ID"
    private static let automationEnvironment: String = "TNT_AUTOMATE_SCREEN_CACHE_PERFORMANCE"
    private static let manualRecordingEnvironment: String = "TNT_MANUAL_SCREEN_CACHE_RECORDING"

    let screen: ScreenUseCasePerformanceScreen?
    let variant: ScreenUseCasePerformanceVariant?
    let measurementDate: Date?
    let dietID: Int?
    let shouldAutomate: Bool
    let shouldRecordManually: Bool

    var isEnabled: Bool {
        screen != nil && variant != nil && measurementDate != nil
    }

    var shouldBypassCacheRead: Bool {
        isEnabled && variant == .cacheBypass
    }

    var shouldResetImageCaches: Bool {
        isEnabled && (shouldAutomate || shouldRecordManually)
    }

    init(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        let parsedScreen: ScreenUseCasePerformanceScreen? = Self.value(
            after: Self.screenArgument,
            in: arguments
        )
        .flatMap(ScreenUseCasePerformanceScreen.init(rawValue:))
        ?? environment[Self.screenEnvironment].flatMap(ScreenUseCasePerformanceScreen.init(rawValue:))

        let parsedVariant: ScreenUseCasePerformanceVariant? = Self.value(
            after: Self.variantArgument,
            in: arguments
        )
        .flatMap(ScreenUseCasePerformanceVariant.init(rawValue:))
        ?? environment[Self.variantEnvironment].flatMap(ScreenUseCasePerformanceVariant.init(rawValue:))

        let dateValue: String? = Self.value(after: Self.dateArgument, in: arguments)
            ?? environment[Self.dateEnvironment]
        let parsedDate: Date? = dateValue.flatMap(Self.parseMeasurementDate)

        let dietIDValue: String? = Self.value(after: Self.dietIDArgument, in: arguments)
            ?? environment[Self.dietIDEnvironment]
        let parsedDietID: Int? = dietIDValue.flatMap(Int.init)

        let requestedAutomation: Bool = arguments.contains(Self.automationArgument)
            || environment[Self.automationEnvironment] == "1"
        let requestedManualRecording: Bool = arguments.contains(Self.manualRecordingArgument)
            || environment[Self.manualRecordingEnvironment] == "1"
        let validDietIdentity: Bool = parsedScreen != .dietReentry || parsedDietID.map { $0 > 0 } == true
        let validInteractionMode: Bool = !(requestedAutomation && requestedManualRecording)
        let validManualRecordingScreen: Bool =
            !requestedManualRecording || parsedScreen == .dietReentry
        let validConfiguration: Bool = parsedScreen != nil
            && parsedVariant != nil
            && parsedDate != nil
            && validDietIdentity
            && validInteractionMode
            && validManualRecordingScreen

        if validConfiguration {
            screen = parsedScreen
            variant = parsedVariant
            measurementDate = parsedDate
            dietID = parsedDietID
            shouldAutomate = requestedAutomation
            shouldRecordManually = requestedManualRecording
        } else {
            screen = nil
            variant = nil
            measurementDate = nil
            dietID = nil
            shouldAutomate = false
            shouldRecordManually = false
        }
    }

    private static func value(after argument: String, in arguments: [String]) -> String? {
        guard let index: [String].Index = arguments.firstIndex(of: argument) else { return nil }
        let valueIndex: [String].Index = arguments.index(after: index)
        guard valueIndex < arguments.endIndex else { return nil }
        return arguments[valueIndex]
    }

    private static func parseMeasurementDate(_ value: String) -> Date? {
        let parts: [Substring] = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year: Int = Int(parts[0]),
              let month: Int = Int(parts[1]),
              let day: Int = Int(parts[2]) else {
            return nil
        }

        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let date: Date = calendar.date(
            from: DateComponents(year: year, month: month, day: day)
        ) else {
            return nil
        }
        let components: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        guard components.year == year, components.month == month, components.day == day else {
            return nil
        }
        return date
    }
}

enum ScreenCacheMeasurementRuntime {
    static let configuration: ScreenUseCasePerformanceConfiguration = .init()

    static func attributes(
        screen: ScreenUseCasePerformanceScreen? = nil,
        phase: String? = nil
    ) -> [String: String] {
        let environment: [String: String] = ProcessInfo.processInfo.environment
        var attributes: [String: String] = [
            "variant.runtime_identity": configuration.variant?.rawValue ?? "invalid",
            "variant.screen_identity": configuration.screen?.rawValue ?? "invalid"
        ]
        if let screen {
            attributes["screen"] = screen.rawValue
        }
        if let phase {
            attributes["measurement.phase"] = phase
        }
        [
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run.id",
            "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "cohort.id",
            "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "flow.id",
            "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "iteration.id",
            "TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE": "cache.namespace"
        ].forEach { environmentKey, attributeKey in
            if let value: String = environment[environmentKey], !value.isEmpty {
                attributes[attributeKey] = value
            }
        }
        return attributes
    }
}

enum ScreenUseCasePerformanceDomainBypassGate {
    private static let measuredPhaseActiveKey: String =
        "TNT_SCREEN_CACHE_PERFORMANCE_MEASURED_PHASE_ACTIVE"

    static func reset() {
        UserDefaults.standard.set(false, forKey: measuredPhaseActiveKey)
    }

    static func activateIfNeeded() {
        let shouldBypassCacheRead: Bool =
            ScreenCacheMeasurementRuntime.configuration.shouldBypassCacheRead
            || ImagePerformanceMeasurementRuntime.configuration.shouldBypassCacheRead
        UserDefaults.standard.set(
            shouldBypassCacheRead,
            forKey: measuredPhaseActiveKey
        )
    }
}

final class ScreenUseCasePerformanceImageBypassGate: @unchecked Sendable {
    static let shared: ScreenUseCasePerformanceImageBypassGate = .init()

    private let lock: NSLock = .init()
    private var active: Bool = false

    func reset() {
        lock.lock()
        active = false
        lock.unlock()
    }

    func activate() {
        lock.lock()
        active = true
        lock.unlock()
    }

    func shouldBypassCacheRead() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
            && (
                ScreenCacheMeasurementRuntime.configuration.shouldBypassCacheRead
                || ImagePerformanceMeasurementRuntime.configuration.shouldBypassCacheRead
            )
    }
}

extension Notification.Name {
    static let screenCachePerformanceSelectTraineeMyPage: Self = .init(
        "TNTScreenCachePerformanceSelectTraineeMyPage"
    )
    static let screenCachePerformanceSelectTraineeHome: Self = .init(
        "TNTScreenCachePerformanceSelectTraineeHome"
    )
    static let screenCachePerformanceOpenDietDetail: Self = .init(
        "TNTScreenCachePerformanceOpenDietDetail"
    )
    static let screenCachePerformanceDismissDietDetail: Self = .init(
        "TNTScreenCachePerformanceDismissDietDetail"
    )
}

enum ScreenUseCasePerformanceEvent: Equatable, Sendable {
    case homeAppeared
    case homeActiveDatesReady
    case homeContentReady(dietIDs: Set<Int>)
    case myPageAppeared
    case myPageContentReady
    case myPageImageTerminal(succeeded: Bool)
    case dietAppeared
    case dietContentReady
    case dietImageTerminal(succeeded: Bool)
    case dietDisappeared
    case manualHomeReentryPrepared
}

enum ScreenUseCasePerformanceDecision: Equatable, Sendable {
    case openPrimeDiet(Int)
    case dismissPrimeDiet
    case selectMyPageBarrier
    case selectHomeBarrier
    case beginMeasuredHomeReentry
    case beginMeasuredDietDetail(Int)
    case beginMeasuredMyPageReentry
    case recordDomainReady
    case recordImageSuccessTerminal
    case completeDiet(imageSucceeded: Bool)
    case completeMyPage(imageSucceeded: Bool)
}

struct ScreenUseCasePerformanceAutomationState: Sendable {
    private enum Step: Sendable {
        case waitingInitialHome
        case waitingPrimeDiet
        case waitingPrimeDietDismissal
        case waitingMyPageBarrier
        case waitingMeasuredHome
        case waitingMeasuredDiet
        case waitingPrimeMyPage
        case waitingHomeBarrier
        case waitingMeasuredMyPage
        case complete
    }

    private struct HomeGate: Sendable {
        var appeared: Bool = false
        var activeDatesReady: Bool = false
        var contentReady: Bool = false
        var dietIDs: Set<Int> = []

        var isReady: Bool {
            appeared && activeDatesReady && contentReady
        }
    }

    private struct ScreenGate: Sendable {
        var appeared: Bool = false
        var contentReady: Bool = false
        var imageTerminal: Bool = false
        var imageSucceeded: Bool = false

        var isReady: Bool {
            appeared && contentReady && imageTerminal
        }
    }

    private let screen: ScreenUseCasePerformanceScreen
    private let dietID: Int?
    private var step: Step = .waitingInitialHome
    private var homeGate: HomeGate = .init()
    private var myPageGate: ScreenGate = .init()
    private var dietGate: ScreenGate = .init()
    private var recordedDomainReady: Bool = false
    private var recordedImageSuccessTerminal: Bool = false

    init(screen: ScreenUseCasePerformanceScreen, dietID: Int?) {
        self.screen = screen
        self.dietID = dietID
    }

    mutating func consume(_ event: ScreenUseCasePerformanceEvent) -> [ScreenUseCasePerformanceDecision] {
        updateGates(event)

        switch (screen, step) {
        case (.dietReentry, .waitingInitialHome):
            guard homeGate.isReady,
                  let dietID,
                  homeGate.dietIDs.contains(dietID) else {
                return []
            }
            dietGate = .init()
            step = .waitingPrimeDiet
            return [.openPrimeDiet(dietID)]

        case (.dietReentry, .waitingPrimeDiet):
            guard dietGate.isReady else { return [] }
            step = .waitingPrimeDietDismissal
            return [.dismissPrimeDiet]

        case (.dietReentry, .waitingPrimeDietDismissal):
            guard event == .dietDisappeared else { return [] }
            myPageGate = .init()
            step = .waitingMyPageBarrier
            return [.selectMyPageBarrier]

        case (.dietReentry, .waitingMyPageBarrier):
            guard myPageGate.isReady else { return [] }
            homeGate = .init()
            step = .waitingMeasuredHome
            return [.beginMeasuredHomeReentry]

        case (.dietReentry, .waitingMeasuredHome):
            guard homeGate.isReady,
                  let dietID,
                  homeGate.dietIDs.contains(dietID) else {
                return []
            }
            dietGate = .init()
            step = .waitingMeasuredDiet
            return [.beginMeasuredDietDetail(dietID)]

        case (.dietReentry, .waitingMeasuredDiet):
            var decisions: [ScreenUseCasePerformanceDecision] = measuredMarkerDecisions(
                event,
                contentReadyEvent: .dietContentReady,
                imageTerminalEvent: .dietImageTerminal(succeeded: true)
            )
            if dietGate.isReady {
                step = .complete
                decisions.append(.completeDiet(imageSucceeded: dietGate.imageSucceeded))
            }
            return decisions

        case (.myPageReentry, .waitingInitialHome):
            guard homeGate.isReady else { return [] }
            myPageGate = .init()
            step = .waitingPrimeMyPage
            return [.selectMyPageBarrier]

        case (.myPageReentry, .waitingPrimeMyPage):
            guard myPageGate.isReady else { return [] }
            homeGate = .init()
            step = .waitingHomeBarrier
            return [.selectHomeBarrier]

        case (.myPageReentry, .waitingHomeBarrier):
            guard homeGate.isReady else { return [] }
            myPageGate = .init()
            step = .waitingMeasuredMyPage
            return [.beginMeasuredMyPageReentry]

        case (.myPageReentry, .waitingMeasuredMyPage):
            var decisions: [ScreenUseCasePerformanceDecision] = measuredMarkerDecisions(
                event,
                contentReadyEvent: .myPageContentReady,
                imageTerminalEvent: .myPageImageTerminal(succeeded: true)
            )
            if myPageGate.isReady {
                step = .complete
                decisions.append(.completeMyPage(imageSucceeded: myPageGate.imageSucceeded))
            }
            return decisions

        default:
            return []
        }
    }

    private mutating func updateGates(_ event: ScreenUseCasePerformanceEvent) {
        switch event {
        case .homeAppeared:
            homeGate.appeared = true
        case .homeActiveDatesReady:
            homeGate.activeDatesReady = true
        case .homeContentReady(let dietIDs):
            homeGate.contentReady = true
            homeGate.dietIDs = dietIDs
        case .myPageAppeared:
            myPageGate.appeared = true
        case .myPageContentReady:
            myPageGate.contentReady = true
        case .myPageImageTerminal(let succeeded):
            guard succeeded || myPageGate.contentReady else { return }
            myPageGate.imageTerminal = true
            myPageGate.imageSucceeded = succeeded
        case .dietAppeared:
            dietGate.appeared = true
        case .dietContentReady:
            dietGate.contentReady = true
        case .dietImageTerminal(let succeeded):
            dietGate.imageTerminal = true
            dietGate.imageSucceeded = succeeded
        case .dietDisappeared:
            break
        case .manualHomeReentryPrepared:
            break
        }
    }

    private mutating func measuredMarkerDecisions(
        _ event: ScreenUseCasePerformanceEvent,
        contentReadyEvent: ScreenUseCasePerformanceEvent,
        imageTerminalEvent: ScreenUseCasePerformanceEvent
    ) -> [ScreenUseCasePerformanceDecision] {
        var decisions: [ScreenUseCasePerformanceDecision] = []
        if event == contentReadyEvent, !recordedDomainReady {
            recordedDomainReady = true
            decisions.append(.recordDomainReady)
        }
        if event == imageTerminalEvent, !recordedImageSuccessTerminal {
            recordedImageSuccessTerminal = true
            decisions.append(.recordImageSuccessTerminal)
        }
        return decisions
    }
}

enum PerformanceSemanticMarker: String, Sendable {
    case actionBegin = "action_begin"
    case domainReady = "domain_ready"
    case imageSuccessTerminal = "image_success_terminal"
    case viewPresented = "view_presented"
}

enum PerformanceSemanticSignpost {
    private static let log: OSLog = OSLog(
        subsystem: "com.parkminseo.TnTTestingLab",
        category: .pointsOfInterest
    )

    static func record(
        _ marker: PerformanceSemanticMarker,
        scenario: String,
        variant: String
    ) {
        let runID: String =
            ProcessInfo.processInfo.environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"]
            ?? "missing"
        os_signpost(
            .event,
            log: log,
            name: "PerformanceSemanticMarker",
            "marker=%{public}@ scenario=%{public}@ variant=%{public}@ run_id=%{public}@",
            marker.rawValue as NSString,
            scenario as NSString,
            variant as NSString,
            runID as NSString
        )
        PerformanceMetricLog.emit(
            kind: "semantic",
            name: marker.rawValue,
            attributes: [
                "scenario": scenario,
                "variant": variant,
                "run.id": runID
            ]
        )
    }
}
#endif
