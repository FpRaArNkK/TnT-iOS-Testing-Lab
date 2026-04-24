//
//  ImagePerformanceMemoryMeasurement.swift
//  Presentation
//
//  Created by 박민서 on 4/2/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

#if TNT_PERFORMANCE_VARIANTS
import Darwin
import os

struct ImagePerformanceMemorySample: Equatable, Sendable {
    let index: Int
    let physicalFootprintBytes: UInt64
    let peakPhysicalFootprintBytes: UInt64
}

struct ImagePerformanceMemorySeriesTracker: Sendable {
    private var nextIndex: Int = 0
    private var peakPhysicalFootprintBytes: UInt64 = 0

    mutating func observePeak(physicalFootprintBytes: UInt64) {
        peakPhysicalFootprintBytes = max(peakPhysicalFootprintBytes, physicalFootprintBytes)
    }

    mutating func record(physicalFootprintBytes: UInt64) -> ImagePerformanceMemorySample {
        observePeak(physicalFootprintBytes: physicalFootprintBytes)
        defer { nextIndex += 1 }
        return .init(
            index: nextIndex,
            physicalFootprintBytes: physicalFootprintBytes,
            peakPhysicalFootprintBytes: peakPhysicalFootprintBytes
        )
    }

    mutating func recordCheckpoint(
        index: Int,
        physicalFootprintBytes: UInt64
    ) -> ImagePerformanceMemorySample {
        observePeak(physicalFootprintBytes: physicalFootprintBytes)
        return .init(
            index: index,
            physicalFootprintBytes: physicalFootprintBytes,
            peakPhysicalFootprintBytes: peakPhysicalFootprintBytes
        )
    }
}

enum ImagePerformanceMemoryAutomationDecision: Equatable, Sendable {
    case reenterHome
    case complete
}

struct ImagePerformanceMemoryAutomationState: Sendable {
    private(set) var acceptedSampleCount: Int = 0

    mutating func consumeIdleSample(index: Int) -> ImagePerformanceMemoryAutomationDecision? {
        guard index == acceptedSampleCount, index <= 6 else { return nil }
        acceptedSampleCount += 1
        return index == 6 ? .complete : .reenterHome
    }
}

extension Notification.Name {
    static let imagePerformanceSelectTrainerFeedback: Self = .init(
        "TNTImagePerformanceSelectTrainerFeedback"
    )
    static let imagePerformanceSelectTrainerHome: Self = .init(
        "TNTImagePerformanceSelectTrainerHome"
    )
    static let imagePerformanceSelectTraineeMyPage: Self = .init(
        "TNTImagePerformanceSelectTraineeMyPage"
    )
    static let imagePerformanceSelectTraineeHome: Self = .init(
        "TNTImagePerformanceSelectTraineeHome"
    )
    static let imagePerformanceScrollToBottom: Self = .init(
        "TNTImagePerformanceScrollToBottom"
    )
    static let imagePerformanceScrollToTop: Self = .init(
        "TNTImagePerformanceScrollToTop"
    )
}

enum ImagePerformanceResponsivenessAutomationDecision: Equatable, Sendable {
    case reenterHome
    case measureScroll
}

struct ImagePerformanceResponsivenessAutomationState: Sendable {
    private enum Phase: Sendable {
        case awaitingInitialTerminal
        case awaitingMeasuredReentry
        case awaitingMeasuredTerminal
        case completed
    }

    private(set) var completedScenarioCount: Int = 0
    private var phase: Phase = .awaitingInitialTerminal

    mutating func consumeTerminal() -> ImagePerformanceResponsivenessAutomationDecision? {
        switch phase {
        case .awaitingInitialTerminal:
            phase = .awaitingMeasuredReentry
            completedScenarioCount += 1
            return .reenterHome
        case .awaitingMeasuredTerminal:
            phase = .completed
            completedScenarioCount += 1
            return .measureScroll
        case .awaitingMeasuredReentry, .completed:
            return nil
        }
    }

    mutating func beginMeasuredReentry() -> Bool {
        guard phase == .awaitingMeasuredReentry else { return false }
        phase = .awaitingMeasuredTerminal
        return true
    }
}

@MainActor
final class ImagePerformanceResponsivenessAutomationController {
    static let shared: ImagePerformanceResponsivenessAutomationController = .init()

    private static let navigationDelayNanoseconds: UInt64 = 1_000_000_000
    private static let preScrollDelayNanoseconds: UInt64 = 500_000_000
    private static let scrollDurationNanoseconds: UInt64 = 700_000_000
    private static let betweenScrollDelayNanoseconds: UInt64 = 500_000_000

    private var state: ImagePerformanceResponsivenessAutomationState = .init()
    private var automationTask: Task<Void, Never>?
    private var measuredReentryActive: Bool = false
    private var trainerDomainReadyRecorded: Bool = false

    func consumeTerminal(screen: ImagePerformanceScreen, succeeded: Bool) {
        guard ImagePerformanceMeasurementRuntime.configuration.shouldAutomateResponsiveness,
              ImagePerformanceMeasurementRuntime.configuration.screen == screen,
              let decision: ImagePerformanceResponsivenessAutomationDecision = state.consumeTerminal() else {
            return
        }

        automationTask?.cancel()
        switch decision {
        case .reenterHome:
            automationTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: Self.navigationDelayNanoseconds)
                guard !Task.isCancelled else { return }
                switch screen {
                case .trainerHome:
                    NotificationCenter.default.post(name: .imagePerformanceSelectTrainerFeedback, object: nil)
                case .traineeHome:
                    NotificationCenter.default.post(name: .imagePerformanceSelectTraineeMyPage, object: nil)
                }

                try? await Task.sleep(nanoseconds: Self.navigationDelayNanoseconds)
                guard !Task.isCancelled,
                      let self,
                      self.state.beginMeasuredReentry() else {
                    return
                }
                ScreenUseCasePerformanceDomainBypassGate.activateIfNeeded()
                ScreenUseCasePerformanceImageBypassGate.shared.activate()
                self.measuredReentryActive = true
                self.recordActionBegin(screen: screen)
                switch screen {
                case .trainerHome:
                    NotificationCenter.default.post(name: .imagePerformanceSelectTrainerHome, object: nil)
                case .traineeHome:
                    NotificationCenter.default.post(name: .imagePerformanceSelectTraineeHome, object: nil)
                }
                self.automationTask = nil
            }

        case .measureScroll:
            recordMeasuredTerminal(screen: screen, succeeded: succeeded)
            automationTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: Self.preScrollDelayNanoseconds)
                guard !Task.isCancelled else { return }
                await self?.performScroll(screen: screen, notification: .imagePerformanceScrollToBottom)

                try? await Task.sleep(nanoseconds: Self.betweenScrollDelayNanoseconds)
                guard !Task.isCancelled else { return }
                await self?.performScroll(screen: screen, notification: .imagePerformanceScrollToTop)

                ImagePerformanceSignpost.recordResponsivenessAutomationCompleted(screen: screen)
                PerformanceMetricLog.emit(
                    kind: "image",
                    name: "ImageResponsivenessAutomationCompleted",
                    attributes: ImagePerformanceMeasurementRuntime.attributes(screen: screen)
                )
                self?.automationTask = nil
            }
        }
    }

    func recordTrainerDomainReady() {
        guard measuredReentryActive,
              !trainerDomainReadyRecorded,
              ImagePerformanceMeasurementRuntime.configuration.screen == .trainerHome else {
            return
        }
        trainerDomainReadyRecorded = true
        recordSemantic(.domainReady, scenario: "trainer-home-domain")
    }

    private func recordActionBegin(screen: ImagePerformanceScreen) {
        scenarios(for: screen).forEach { scenario in
            recordSemantic(.actionBegin, scenario: scenario)
        }
    }

    private func recordMeasuredTerminal(
        screen: ImagePerformanceScreen,
        succeeded: Bool
    ) {
        guard measuredReentryActive else { return }
        let imageScenario: String
        switch screen {
        case .trainerHome:
            imageScenario = "trainer-home-profile-image"
            recordSemantic(.viewPresented, scenario: "trainer-home-domain")
        case .traineeHome:
            imageScenario = "trainee-home-diet-image"
        }
        if succeeded {
            recordSemantic(.imageSuccessTerminal, scenario: imageScenario)
        }
        recordSemantic(.viewPresented, scenario: imageScenario)
        measuredReentryActive = false
    }

    private func scenarios(for screen: ImagePerformanceScreen) -> [String] {
        switch screen {
        case .trainerHome:
            ["trainer-home-domain", "trainer-home-profile-image"]
        case .traineeHome:
            ["trainee-home-diet-image"]
        }
    }

    private func recordSemantic(
        _ marker: PerformanceSemanticMarker,
        scenario: String
    ) {
        PerformanceSemanticSignpost.record(
            marker,
            scenario: scenario,
            variant: ImagePerformanceMeasurementRuntime.configuration.variant?.rawValue
                ?? "invalid"
        )
    }

    private func performScroll(screen: ImagePerformanceScreen, notification: Notification.Name) async {
        ImagePerformanceScenarioRecorder.shared.scrollChanged(screen: screen)
        NotificationCenter.default.post(name: notification, object: nil)
        try? await Task.sleep(nanoseconds: Self.scrollDurationNanoseconds)
        guard !Task.isCancelled else { return }
        ImagePerformanceScenarioRecorder.shared.automatedScrollEnded(screen: screen)
    }
}

@MainActor
final class ImagePerformanceMemoryAutomationController {
    static let shared: ImagePerformanceMemoryAutomationController = .init()

    private static let feedbackDurationNanoseconds: UInt64 = 1_000_000_000

    private var state: ImagePerformanceMemoryAutomationState = .init()
    private var reentryTask: Task<Void, Never>?

    func consumeIdleSample(screen: ImagePerformanceScreen, index: Int) {
        guard ImagePerformanceMeasurementRuntime.configuration.shouldAutomateMemorySeries,
              ImagePerformanceMeasurementRuntime.configuration.screen == screen,
              let decision: ImagePerformanceMemoryAutomationDecision = state.consumeIdleSample(index: index) else {
            return
        }

        switch decision {
        case .reenterHome:
            reentryTask?.cancel()
            switch screen {
            case .trainerHome:
                NotificationCenter.default.post(name: .imagePerformanceSelectTrainerFeedback, object: nil)
            case .traineeHome:
                NotificationCenter.default.post(name: .imagePerformanceSelectTraineeMyPage, object: nil)
            }
            reentryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: Self.feedbackDurationNanoseconds)
                guard !Task.isCancelled else { return }
                switch screen {
                case .trainerHome:
                    NotificationCenter.default.post(name: .imagePerformanceSelectTrainerHome, object: nil)
                case .traineeHome:
                    NotificationCenter.default.post(name: .imagePerformanceSelectTraineeHome, object: nil)
                }
                self?.reentryTask = nil
            }

        case .complete:
            ImagePerformanceMemorySignpost.recordSeriesCompleted(screen: screen, sampleCount: state.acceptedSampleCount)
            var attributes: [String: String] = ImagePerformanceMeasurementRuntime.attributes(screen: screen)
            attributes["memory.sample_count"] = String(state.acceptedSampleCount)
            PerformanceMetricLog.emit(kind: "memory", name: "ImageMemorySeriesCompleted", attributes: attributes)
        }
    }
}

final class ImagePerformanceMemorySampler: @unchecked Sendable {
    static let shared: ImagePerformanceMemorySampler = .init()

    private static let sampleInterval: DispatchTimeInterval = .milliseconds(100)

    private let lock: NSLock = .init()
    private let queue: DispatchQueue = .init(
        label: "com.parkminseo.TnTTestingLab.image-performance-memory",
        qos: .utility
    )
    private let physicalFootprint: () -> UInt64?
    private var tracker: ImagePerformanceMemorySeriesTracker = .init()
    private var timer: DispatchSourceTimer?

    init(physicalFootprint: @escaping () -> UInt64? = ImagePerformanceMemoryFootprint.currentBytes) {
        self.physicalFootprint = physicalFootprint
    }

    func startIfNeeded() {
        lock.lock()
        guard timer == nil else {
            lock.unlock()
            return
        }

        let timer: DispatchSourceTimer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: Self.sampleInterval)
        timer.setEventHandler { [weak self] in
            self?.observeCurrentFootprint()
        }
        self.timer = timer
        lock.unlock()
        timer.resume()
    }

    func recordTerminal() -> ImagePerformanceMemorySample? {
        guard let currentBytes: UInt64 = physicalFootprint() else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return tracker.record(physicalFootprintBytes: currentBytes)
    }

    func recordCheckpoint(index: Int) -> ImagePerformanceMemorySample? {
        guard let currentBytes: UInt64 = physicalFootprint() else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return tracker.recordCheckpoint(index: index, physicalFootprintBytes: currentBytes)
    }

    private func observeCurrentFootprint() {
        guard let currentBytes: UInt64 = physicalFootprint() else { return }
        lock.lock()
        tracker.observePeak(physicalFootprintBytes: currentBytes)
        lock.unlock()
    }
}

enum ImagePerformanceMemoryFootprint {
    static func currentBytes() -> UInt64? {
        var info: task_vm_info_data_t = .init()
        var count: mach_msg_type_number_t = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result: kern_return_t = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                task_info(
                    mach_task_self_,
                    task_flavor_t(TASK_VM_INFO),
                    reboundPointer,
                    &count
                )
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return info.phys_footprint
    }
}

enum ImagePerformanceMemorySignpost {
    private static let log: OSLog = OSLog(
        subsystem: "com.parkminseo.TnTTestingLab",
        category: .pointsOfInterest
    )

    static func recordTerminal(
        screen: ImagePerformanceScreen,
        sample: ImagePerformanceMemorySample
    ) {
        record(name: "ImageMemorySample", screen: screen, sample: sample)
    }

    static func recordIdle(
        screen: ImagePerformanceScreen,
        sample: ImagePerformanceMemorySample
    ) {
        record(name: "ImageMemoryIdleSample", screen: screen, sample: sample)
    }

    static func recordSeriesCompleted(screen: ImagePerformanceScreen, sampleCount: Int) {
        let identity: ImagePerformanceTraceIdentity = .current
        os_signpost(
            .event,
            log: log,
            name: "ImageMemorySeriesCompleted",
            "screen=%{public}@ variant=%{public}@ run_id=%{public}@ sample_count=%{public}d thermal=%{public}@",
            screen.rawValue as NSString,
            identity.variant as NSString,
            identity.runID as NSString,
            sampleCount,
            identity.thermalState as NSString
        )
    }

    private static func record(
        name: StaticString,
        screen: ImagePerformanceScreen,
        sample: ImagePerformanceMemorySample
    ) {
        let identity: ImagePerformanceTraceIdentity = .current
        os_signpost(
            .event,
            log: log,
            name: name,
            """
            screen=%{public}@ variant=%{public}@ run_id=%{public}@ index=%{public}d \
            footprint_bytes=%{public}llu peak_bytes=%{public}llu thermal=%{public}@
            """,
            screen.rawValue as NSString,
            identity.variant as NSString,
            identity.runID as NSString,
            sample.index,
            sample.physicalFootprintBytes,
            sample.peakPhysicalFootprintBytes,
            identity.thermalState as NSString
        )
    }
}

struct ImagePerformanceTraceIdentity {
    let variant: String
    let runID: String
    let thermalState: String

    static var current: Self {
        let environment: [String: String] = ProcessInfo.processInfo.environment
        return .init(
            variant: ImagePerformanceMeasurementRuntime.configuration.variant?.rawValue ?? "invalid",
            runID: environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"] ?? "missing",
            thermalState: ProcessInfo.processInfo.thermalState.imagePerformanceName
        )
    }
}

private extension ProcessInfo.ThermalState {
    var imagePerformanceName: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}
#endif
