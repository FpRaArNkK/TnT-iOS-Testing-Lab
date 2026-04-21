//
//  ImagePerformanceMeasurement.swift
//  Presentation
//
//  Created by 박민서 on 4/2/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

#if TNT_PERFORMANCE_VARIANTS
import os

enum ImagePerformanceScreen: String, CaseIterable, Sendable {
    case trainerHome = "trainer-home"
    case traineeHome = "trainee-home"

    var requiredImageCount: Int {
        switch self {
        case .trainerHome: 6
        case .traineeHome: 3
        }
    }
}

enum ImagePerformanceVariant: String, Sendable {
    case historicalBaseline = "historical-baseline", existingCandidate = "existing-candidate"
    case currentBaseline = "current-baseline"
    case newCandidate = "new-candidate"
    case cacheBypass = "cache-bypass"
    case cacheEnabled = "cache-enabled"
}

struct ImagePerformanceRuntimeConfiguration: Equatable, Sendable {
    private static let screenArgument: String = "-TNTImagePerformanceScreen"
    private static let variantArgument: String = "-TNTImagePerformanceVariant"
    private static let dateArgument: String = "-TNTImagePerformanceDate"
    private static let resetArgument: String = "-TNTResetImageCaches"
    private static let automateMemorySeriesArgument: String = "-TNTAutomateImagePerformanceMemorySeries"
    private static let automateResponsivenessArgument: String = "-TNTAutomateImagePerformanceResponsiveness"
    private static let screenEnvironment: String = "TNT_IMAGE_PERFORMANCE_SCREEN"
    private static let variantEnvironment: String = "TNT_IMAGE_PERFORMANCE_VARIANT"
    private static let dateEnvironment: String = "TNT_IMAGE_PERFORMANCE_DATE"
    private static let resetEnvironment: String = "TNT_IMAGE_PERFORMANCE_RESET_CACHES"

    let screen: ImagePerformanceScreen?
    let variant: ImagePerformanceVariant?
    let measurementDate: Date?
    let shouldResetImageCaches: Bool
    let shouldAutomateMemorySeries: Bool
    let shouldAutomateResponsiveness: Bool

    var isEnabled: Bool { screen != nil && variant != nil }
    var usesTrainerHistoricalBaseline: Bool {
        screen == .trainerHome && variant == .historicalBaseline
    }
    var usesTraineeCurrentBaseline: Bool {
        screen == .traineeHome && variant == .currentBaseline
    }
    var shouldBypassCacheRead: Bool {
        isEnabled && variant == .cacheBypass
    }

    init(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        let screenArgumentValue: String? = Self.value(after: Self.screenArgument, in: arguments)
        let argumentValue: String? = Self.value(after: Self.variantArgument, in: arguments)
        let dateArgumentValue: String? = Self.value(after: Self.dateArgument, in: arguments)
        let screenValue: String? = screenArgumentValue ?? environment[Self.screenEnvironment]
        let variantValue: String? = argumentValue ?? environment[Self.variantEnvironment]
        let dateValue: String? = dateArgumentValue ?? environment[Self.dateEnvironment]
        let parsedScreen: ImagePerformanceScreen? = screenValue.flatMap(ImagePerformanceScreen.init(rawValue:))
        let parsedVariant: ImagePerformanceVariant? = variantValue.flatMap(ImagePerformanceVariant.init(rawValue:))
        let parsedDate: Date? = dateValue.flatMap(Self.parseMeasurementDate)
        if Self.isValidPair(screen: parsedScreen, variant: parsedVariant),
           dateValue == nil || parsedDate != nil {
            self.screen = parsedScreen
            self.variant = parsedVariant
            self.measurementDate = parsedDate
            self.shouldResetImageCaches = arguments.contains(Self.resetArgument)
                || environment[Self.resetEnvironment] == "1"
            self.shouldAutomateMemorySeries = parsedScreen != nil
                && arguments.contains(Self.automateMemorySeriesArgument)
            self.shouldAutomateResponsiveness = arguments.contains(Self.automateResponsivenessArgument)
        } else {
            self.screen = nil
            self.variant = nil
            self.measurementDate = nil
            self.shouldResetImageCaches = false
            self.shouldAutomateMemorySeries = false
            self.shouldAutomateResponsiveness = false
        }
    }

    private static func value(after argument: String, in arguments: [String]) -> String? {
        guard let index: [String].Index = arguments.firstIndex(of: argument) else { return nil }
        let valueIndex: [String].Index = arguments.index(after: index)
        guard valueIndex < arguments.endIndex else { return nil }
        let value: String = arguments[valueIndex]
        return value.hasPrefix("-") ? nil : value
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
        guard let date: Date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return nil
        }
        let components: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        guard components.year == year, components.month == month, components.day == day else { return nil }
        return date
    }

    private static func isValidPair(
        screen: ImagePerformanceScreen?,
        variant: ImagePerformanceVariant?
    ) -> Bool {
        switch (screen, variant) {
        case (.trainerHome, .historicalBaseline), (.trainerHome, .existingCandidate),
             (.traineeHome, .currentBaseline), (.traineeHome, .newCandidate),
             (.trainerHome, .cacheBypass), (.trainerHome, .cacheEnabled),
             (.traineeHome, .cacheBypass), (.traineeHome, .cacheEnabled):
            true
        default:
            false
        }
    }
}

enum ImagePerformanceMeasurementRuntime {
    static let configuration: ImagePerformanceRuntimeConfiguration = .init()

    static func resetCachesIfRequested() async throws {
        guard (configuration.isEnabled && configuration.shouldResetImageCaches)
            || ScreenCacheMeasurementRuntime.configuration.shouldResetImageCaches else { return }
        try await RemoteImagePipeline.shared.resetForPerformanceMeasurement()
    }

    static func attributes(screen: ImagePerformanceScreen? = nil) -> [String: String] {
        let environment: [String: String] = ProcessInfo.processInfo.environment
        var attributes: [String: String] = [
            "variant.runtime_identity": configuration.variant?.rawValue ?? "invalid",
            "variant.screen_identity": configuration.screen?.rawValue ?? "invalid"
        ]
        if let screen {
            attributes["screen"] = screen.rawValue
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

@MainActor
final class ImagePerformanceScenarioRecorder {
    static let shared: ImagePerformanceScenarioRecorder = .init()

    private struct ScenarioState {
        let expectedResourceIDs: Set<String>
        let startedAt: Date
        let signpostID: OSSignpostID
        var terminalResourceIDs: Set<String> = []
        var successCount: Int = 0
        var failureCount: Int = 0
        var isComplete: Bool = false
    }

    private static let scrollEndDelayNanoseconds: UInt64 = 500_000_000
    private static let memoryIdleDelayNanoseconds: UInt64 = 2_000_000_000

    private let configuredScreen: () -> ImagePerformanceScreen?
    private var scenarios: [ImagePerformanceScreen: ScenarioState] = [:]
    private var mismatchedResourceSets: [ImagePerformanceScreen: Set<String>] = [:]
    private var scrollSignpostIDs: [ImagePerformanceScreen: OSSignpostID] = [:]
    private var scrollEndTasks: [ImagePerformanceScreen: Task<Void, Never>] = [:]
    private var memoryIdleTasks: [ImagePerformanceScreen: Task<Void, Never>] = [:]

    init(
        configuredScreen: @escaping () -> ImagePerformanceScreen? = {
            ImagePerformanceMeasurementRuntime.configuration.screen
        }
    ) {
        self.configuredScreen = configuredScreen
    }

    func beginScenario(
        screen: ImagePerformanceScreen,
        resourceIDs: [String]
    ) {
        guard configuredScreen() == screen else { return }

        let uniqueResourceIDs: Set<String> = Set(resourceIDs)
        guard !uniqueResourceIDs.isEmpty else { return }
        guard uniqueResourceIDs.count == screen.requiredImageCount else {
            recordContractMismatch(screen: screen, resourceIDs: uniqueResourceIDs)
            return
        }
        if let current: ScenarioState = scenarios[screen],
           !current.isComplete,
           current.expectedResourceIDs == uniqueResourceIDs {
            return
        }

        ImagePerformanceMemorySampler.shared.startIfNeeded()
        let signpostID: OSSignpostID = ImagePerformanceSignpost.beginScenario(screen: screen)
        scenarios[screen] = .init(
            expectedResourceIDs: uniqueResourceIDs,
            startedAt: Date(),
            signpostID: signpostID
        )

        var attributes: [String: String] = ImagePerformanceMeasurementRuntime.attributes(screen: screen)
        attributes["expected_image_count"] = String(uniqueResourceIDs.count)
        PerformanceMetricLog.emit(kind: "image", name: "ScenarioImagesStarted", attributes: attributes)
    }

    @discardableResult
    func recordTerminal(
        screen: ImagePerformanceScreen,
        resourceID: String,
        succeeded: Bool
    ) -> Bool {
        guard configuredScreen() == screen else { return false }
        guard var state: ScenarioState = scenarios[screen],
              !state.isComplete,
              state.expectedResourceIDs.contains(resourceID),
              state.terminalResourceIDs.insert(resourceID).inserted else {
            return false
        }

        if succeeded {
            state.successCount += 1
        } else {
            state.failureCount += 1
        }

        ImagePerformanceSignpost.recordImageReady(
            screen: screen,
            resourceID: resourceID,
            succeeded: succeeded
        )
        var readyAttributes: [String: String] = ImagePerformanceMeasurementRuntime.attributes(screen: screen)
        readyAttributes["resource.id"] = resourceID
        readyAttributes["terminal.result"] = succeeded ? "success" : "failure"
        PerformanceMetricLog.emit(kind: "image", name: "ImageReadyForState", attributes: readyAttributes)

        if state.terminalResourceIDs.count == state.expectedResourceIDs.count {
            state.isComplete = true
            let durationMilliseconds: Int = max(0, Int(Date().timeIntervalSince(state.startedAt) * 1_000))
            let memorySample: ImagePerformanceMemorySample? = ImagePerformanceMemorySampler.shared.recordTerminal()
            ImagePerformanceSignpost.recordScenarioTerminal(
                screen: screen,
                successCount: state.successCount,
                failureCount: state.failureCount
            )
            if let memorySample {
                ImagePerformanceMemorySignpost.recordTerminal(screen: screen, sample: memorySample)
                scheduleMemoryIdleCheckpoint(screen: screen, sampleIndex: memorySample.index)
            }
            ImagePerformanceSignpost.endScenario(
                screen: screen,
                signpostID: state.signpostID,
                successCount: state.successCount,
                failureCount: state.failureCount
            )
            var terminalAttributes: [String: String] = ImagePerformanceMeasurementRuntime.attributes(screen: screen)
            terminalAttributes["expected_image_count"] = String(state.expectedResourceIDs.count)
            terminalAttributes["ready_success_count"] = String(state.successCount)
            terminalAttributes["ready_failure_count"] = String(state.failureCount)
            terminalAttributes["scenario_images_terminal_ms"] = String(durationMilliseconds)
            if let memorySample {
                terminalAttributes["memory.sample_index"] = String(memorySample.index)
                terminalAttributes["memory.physical_footprint_bytes"] = String(memorySample.physicalFootprintBytes)
                terminalAttributes["memory.peak_physical_footprint_bytes"] = String(
                    memorySample.peakPhysicalFootprintBytes
                )
            }
            PerformanceMetricLog.emit(
                kind: "image",
                name: "ScenarioImagesTerminal",
                attributes: terminalAttributes
            )
            ImagePerformanceResponsivenessAutomationController.shared.consumeTerminal(
                screen: screen,
                succeeded: state.failureCount == 0
                    && state.successCount == state.expectedResourceIDs.count
            )
        }

        scenarios[screen] = state
        return state.isComplete
    }

    func endScenario(screen: ImagePerformanceScreen) {
        memoryIdleTasks[screen]?.cancel()
        memoryIdleTasks[screen] = nil
        if let state: ScenarioState = scenarios.removeValue(forKey: screen), !state.isComplete {
            ImagePerformanceSignpost.endScenario(
                screen: screen,
                signpostID: state.signpostID,
                successCount: state.successCount,
                failureCount: state.failureCount
            )
            var attributes: [String: String] = ImagePerformanceMeasurementRuntime.attributes(screen: screen)
            attributes["ready_success_count"] = String(state.successCount)
            attributes["ready_failure_count"] = String(state.failureCount)
            attributes["terminal.result"] = "cancelled"
            PerformanceMetricLog.emit(kind: "image", name: "ScenarioImagesCancelled", attributes: attributes)
        }
        endScroll(screen: screen)
    }

    func scrollChanged(screen: ImagePerformanceScreen) {
        guard configuredScreen() == screen else { return }
        scrollEndTasks[screen]?.cancel()
        scrollEndTasks[screen] = nil
        guard scrollSignpostIDs[screen] == nil else { return }
        scrollSignpostIDs[screen] = ImagePerformanceSignpost.beginScroll(screen: screen)
        PerformanceMetricLog.emit(
            kind: "image",
            name: "ImageListScrollStarted",
            attributes: ImagePerformanceMeasurementRuntime.attributes(screen: screen)
        )
    }

    func scrollEnded(screen: ImagePerformanceScreen) {
        guard scrollSignpostIDs[screen] != nil else { return }
        scrollEndTasks[screen]?.cancel()
        scrollEndTasks[screen] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.scrollEndDelayNanoseconds)
            guard !Task.isCancelled else { return }
            self?.endScroll(screen: screen)
        }
    }

    func automatedScrollEnded(screen: ImagePerformanceScreen) {
        endScroll(screen: screen)
    }

    private func endScroll(screen: ImagePerformanceScreen) {
        scrollEndTasks[screen]?.cancel()
        scrollEndTasks[screen] = nil
        guard let signpostID: OSSignpostID = scrollSignpostIDs.removeValue(forKey: screen) else { return }
        ImagePerformanceSignpost.endScroll(screen: screen, signpostID: signpostID)
        PerformanceMetricLog.emit(
            kind: "image",
            name: "ImageListScroll",
            attributes: ImagePerformanceMeasurementRuntime.attributes(screen: screen)
        )
    }

    private func scheduleMemoryIdleCheckpoint(
        screen: ImagePerformanceScreen,
        sampleIndex: Int
    ) {
        memoryIdleTasks[screen]?.cancel()
        memoryIdleTasks[screen] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.memoryIdleDelayNanoseconds)
            guard !Task.isCancelled else { return }
            let memorySample: ImagePerformanceMemorySample? = ImagePerformanceMemorySampler.shared.recordCheckpoint(
                index: sampleIndex
            )
            guard let memorySample else {
                return
            }
            ImagePerformanceMemorySignpost.recordIdle(screen: screen, sample: memorySample)
            var attributes: [String: String] = ImagePerformanceMeasurementRuntime.attributes(screen: screen)
            attributes["memory.sample_index"] = String(memorySample.index)
            attributes["memory.physical_footprint_bytes"] = String(memorySample.physicalFootprintBytes)
            attributes["memory.peak_physical_footprint_bytes"] = String(memorySample.peakPhysicalFootprintBytes)
            PerformanceMetricLog.emit(kind: "memory", name: "ImageMemoryIdleSample", attributes: attributes)
            self?.memoryIdleTasks[screen] = nil
            ImagePerformanceMemoryAutomationController.shared.consumeIdleSample(
                screen: screen,
                index: memorySample.index
            )
        }
    }

    private func recordContractMismatch(
        screen: ImagePerformanceScreen,
        resourceIDs: Set<String>
    ) {
        guard mismatchedResourceSets[screen] != resourceIDs else { return }
        mismatchedResourceSets[screen] = resourceIDs
        var attributes: [String: String] = ImagePerformanceMeasurementRuntime.attributes(screen: screen)
        attributes["expected_image_count"] = String(screen.requiredImageCount)
        attributes["actual_image_count"] = String(resourceIDs.count)
        PerformanceMetricLog.emit(kind: "image", name: "ScenarioImageContractMismatch", attributes: attributes)
    }
}

enum ImagePerformanceSignpost {
    private static let log: OSLog = OSLog(
        subsystem: "com.parkminseo.TnTTestingLab",
        category: .pointsOfInterest
    )

    static func beginScenario(screen: ImagePerformanceScreen) -> OSSignpostID {
        let signpostID: OSSignpostID = OSSignpostID(log: log)
        switch screen {
        case .trainerHome:
            os_signpost(.begin, log: log, name: "TrainerImageScenario", signpostID: signpostID)
        case .traineeHome:
            os_signpost(.begin, log: log, name: "TraineeImageScenario", signpostID: signpostID)
        }
        return signpostID
    }

    static func endScenario(
        screen: ImagePerformanceScreen,
        signpostID: OSSignpostID,
        successCount: Int,
        failureCount: Int
    ) {
        switch screen {
        case .trainerHome:
            os_signpost(
                .end,
                log: log,
                name: "TrainerImageScenario",
                signpostID: signpostID,
                "success=%{public}d failure=%{public}d",
                successCount,
                failureCount
            )
        case .traineeHome:
            os_signpost(
                .end,
                log: log,
                name: "TraineeImageScenario",
                signpostID: signpostID,
                "success=%{public}d failure=%{public}d",
                successCount,
                failureCount
            )
        }
    }

    static func recordImageReady(
        screen: ImagePerformanceScreen,
        resourceID: String,
        succeeded: Bool
    ) {
        os_signpost(
            .event,
            log: log,
            name: "ImageReadyForState",
            "screen=%{public}@ resource=%{public}@ success=%{public}d",
            screen.rawValue as NSString,
            resourceID as NSString,
            succeeded ? 1 : 0
        )
    }

    static func recordScenarioTerminal(
        screen: ImagePerformanceScreen,
        successCount: Int,
        failureCount: Int
    ) {
        let identity: ImagePerformanceTraceIdentity = .current
        os_signpost(
            .event,
            log: log,
            name: "ScenarioImagesTerminal",
            "screen=%{public}@ variant=%{public}@ run_id=%{public}@ success=%{public}d failure=%{public}d thermal=%{public}@",
            screen.rawValue as NSString,
            identity.variant as NSString,
            identity.runID as NSString,
            successCount,
            failureCount,
            identity.thermalState as NSString
        )
    }

    static func beginImageRequest(resourceID: String) -> OSSignpostID {
        let signpostID: OSSignpostID = OSSignpostID(log: log)
        os_signpost(
            .begin,
            log: log,
            name: "ImageRequest",
            signpostID: signpostID,
            "resource=%{public}@",
            resourceID as NSString
        )
        return signpostID
    }

    static func endImageRequest(signpostID: OSSignpostID) {
        os_signpost(.end, log: log, name: "ImageRequest", signpostID: signpostID)
    }

    static func beginImageDataMaterialization(resourceID: String) -> OSSignpostID {
        let signpostID: OSSignpostID = OSSignpostID(log: log)
        os_signpost(
            .begin,
            log: log,
            name: "ImageDataMaterialization",
            signpostID: signpostID,
            "resource=%{public}@",
            resourceID as NSString
        )
        return signpostID
    }

    static func endImageDataMaterialization(signpostID: OSSignpostID) {
        os_signpost(.end, log: log, name: "ImageDataMaterialization", signpostID: signpostID)
    }

    static func beginScroll(screen: ImagePerformanceScreen) -> OSSignpostID {
        let signpostID: OSSignpostID = OSSignpostID(log: log)
        os_signpost(
            .begin,
            log: log,
            name: "ImageListScroll",
            signpostID: signpostID,
            "screen=%{public}@",
            screen.rawValue as NSString
        )
        return signpostID
    }

    static func endScroll(screen: ImagePerformanceScreen, signpostID: OSSignpostID) {
        os_signpost(
            .end,
            log: log,
            name: "ImageListScroll",
            signpostID: signpostID,
            "screen=%{public}@",
            screen.rawValue as NSString
        )
    }

    static func recordResponsivenessAutomationCompleted(screen: ImagePerformanceScreen) {
        let identity: ImagePerformanceTraceIdentity = .current
        os_signpost(
            .event,
            log: log,
            name: "ImageResponsivenessAutomationCompleted",
            "screen=%{public}@ variant=%{public}@ run_id=%{public}@ thermal=%{public}@",
            screen.rawValue as NSString,
            identity.variant as NSString,
            identity.runID as NSString,
            identity.thermalState as NSString
        )
    }
}
#endif
