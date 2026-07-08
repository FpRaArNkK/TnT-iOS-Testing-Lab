//
//  ScreenUseCasePerformanceAutomation.swift
//  Presentation
//
//  Created by 박민서 on 4/11/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

#if TNT_PERFORMANCE_VARIANTS
import os
import UIKit

@MainActor
final class ScreenCacheAutomationController {
    static let shared: ScreenCacheAutomationController = .init()

    private let configuration: ScreenUseCasePerformanceConfiguration
    private var state: ScreenUseCasePerformanceAutomationState?
    private var manualRecordingState: ScreenCacheManualState?
    private var journeySignpostID: OSSignpostID?
    private var homeSignpostID: OSSignpostID?
    private var detailSignpostID: OSSignpostID?
    private var myPageSignpostID: OSSignpostID?

    init(configuration: ScreenUseCasePerformanceConfiguration = .init()) {
        self.configuration = configuration
        guard configuration.isEnabled,
              let screen: ScreenUseCasePerformanceScreen = configuration.screen else {
            return
        }
        if configuration.shouldAutomate {
            state = .init(screen: screen, dietID: configuration.dietID)
        } else if configuration.shouldRecordManually,
                  screen == .dietReentry,
                  let dietID: Int = configuration.dietID {
            manualRecordingState = .init(dietID: dietID)
        } else {
            return
        }
        ScreenUseCasePerformanceDomainBypassGate.reset()
        ScreenUseCasePerformanceImageBypassGate.shared.reset()
        PerformanceMetricLog.emit(
            kind: configuration.shouldAutomate ? "screen_cache" : "screen_cache_recording",
            name: configuration.shouldAutomate
                ? "ScreenCacheAutomationStarted"
                : "ScreenCacheManualRecordingStarted",
            attributes: ScreenCacheMeasurementRuntime.attributes(screen: screen)
        )
    }

    func consume(_ event: ScreenUseCasePerformanceEvent) {
        if var state {
            let decisions: [ScreenUseCasePerformanceDecision] = state.consume(event)
            self.state = state
            decisions.forEach(apply)
            return
        }
        if var manualRecordingState {
            let decisions: [ScreenCacheManualDecision] =
                manualRecordingState.consume(event)
            self.manualRecordingState = manualRecordingState
            decisions.forEach(applyManualRecording)
        }
    }

    private func applyManualRecording(
        _ decision: ScreenCacheManualDecision
    ) {
        switch decision {
        case .prepareHomeReentry:
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await ScreenCacheServerPhaseMarker.markMeasuredPhase()
                    ScreenUseCasePerformanceDomainBypassGate.activateIfNeeded()
                    consume(.manualHomeReentryPrepared)
                } catch {
                    recordManualRecordingFailure(
                        stage: "prepare_home_reentry",
                        error: error
                    )
                    ScreenCacheManualRecordingOperatorCue.failure()
                }
            }

        case .homeReentryReady:
            recordManualRecordingMarker("home_reentry_ready")
            ScreenCacheManualRecordingOperatorCue.ready()

        case .prepareDietDetail:
            ScreenUseCasePerformanceImageBypassGate.shared.activate()
            recordManualRecordingMarker("diet_detail_ready")
            ScreenCacheManualRecordingOperatorCue.ready()

        case .completeDiet(let imageSucceeded):
            var attributes: [String: String] = ScreenCacheMeasurementRuntime.attributes(
                screen: .dietReentry,
                phase: "recording"
            )
            attributes["image.terminal_result"] = imageSucceeded ? "success" : "failure"
            PerformanceMetricLog.emit(
                kind: "screen_cache_recording",
                name: "ScreenCacheManualRecordingCompleted",
                attributes: attributes
            )
        }
    }

    private func recordManualRecordingMarker(_ marker: String) {
        PerformanceMetricLog.emit(
            kind: "screen_cache_recording",
            name: marker,
            attributes: ScreenCacheMeasurementRuntime.attributes(
                screen: .dietReentry,
                phase: "recording"
            )
        )
    }

    private func recordManualRecordingFailure(stage: String, error: Error) {
        var attributes: [String: String] = ScreenCacheMeasurementRuntime.attributes(
            screen: .dietReentry,
            phase: "recording"
        )
        attributes["recording.stage"] = stage
        attributes["error.type"] = String(describing: type(of: error))
        PerformanceMetricLog.emit(
            kind: "screen_cache_recording",
            name: "ScreenCacheManualRecordingFailed",
            attributes: attributes
        )
    }

    private func apply(_ decision: ScreenUseCasePerformanceDecision) {
        switch decision {
        case .openPrimeDiet(let dietID):
            postAfterYield(name: .screenCachePerformanceOpenDietDetail, object: dietID)

        case .dismissPrimeDiet:
            postAfterYield(name: .screenCachePerformanceDismissDietDetail)

        case .selectMyPageBarrier:
            postAfterYield(name: .screenCachePerformanceSelectTraineeMyPage)

        case .selectHomeBarrier:
            postAfterYield(name: .screenCachePerformanceSelectTraineeHome)

        case .beginMeasuredHomeReentry:
            beginMeasuredPhase(screen: .dietReentry) { [weak self] in
                guard let self else { return }
                journeySignpostID = ScreenUseCasePerformanceSignpost.beginDietJourney()
                homeSignpostID = ScreenUseCasePerformanceSignpost.beginDietHomeReentry()
                recordSemantic(.actionBegin, screen: .dietReentry)
                recordMarker(screen: .dietReentry, marker: "journey_started", phase: "home_reentry")
                postAfterYield(name: .screenCachePerformanceSelectTraineeHome)
            }

        case .beginMeasuredDietDetail(let dietID):
            if let homeSignpostID {
                ScreenUseCasePerformanceSignpost.endDietHomeReentry(homeSignpostID)
                self.homeSignpostID = nil
            }
            recordMarker(screen: .dietReentry, marker: "home_view_presented", phase: "home_reentry")
            beginMeasuredPhase(screen: .dietReentry, advanceByMs: 0) { [weak self] in
                guard let self else { return }
                ScreenUseCasePerformanceImageBypassGate.shared.activate()
                detailSignpostID = ScreenUseCasePerformanceSignpost.beginDietDetailOpen()
                postAfterYield(name: .screenCachePerformanceOpenDietDetail, object: dietID)
            }

        case .beginMeasuredMyPageReentry:
            beginMeasuredPhase(screen: .myPageReentry) { [weak self] in
                guard let self else { return }
                ScreenUseCasePerformanceImageBypassGate.shared.activate()
                myPageSignpostID = ScreenUseCasePerformanceSignpost.beginMyPageReentry()
                recordSemantic(.actionBegin, screen: .myPageReentry)
                recordMarker(screen: .myPageReentry, marker: "journey_started", phase: "my_page_reentry")
                postAfterYield(name: .screenCachePerformanceSelectTraineeMyPage)
            }

        case .recordDomainReady:
            if let screen: ScreenUseCasePerformanceScreen = configuration.screen {
                recordSemantic(.domainReady, screen: screen)
            }

        case .recordImageSuccessTerminal:
            if let screen: ScreenUseCasePerformanceScreen = configuration.screen {
                recordSemantic(.imageSuccessTerminal, screen: screen)
            }

        case .completeDiet(let imageSucceeded):
            if let detailSignpostID {
                ScreenUseCasePerformanceSignpost.endDietDetailOpen(detailSignpostID)
                self.detailSignpostID = nil
            }
            if let journeySignpostID {
                ScreenUseCasePerformanceSignpost.endDietJourney(journeySignpostID)
                self.journeySignpostID = nil
            }
            recordSemantic(.viewPresented, screen: .dietReentry)
            recordTerminal(screen: .dietReentry, imageSucceeded: imageSucceeded)

        case .completeMyPage(let imageSucceeded):
            if let myPageSignpostID {
                ScreenUseCasePerformanceSignpost.endMyPageReentry(myPageSignpostID)
                self.myPageSignpostID = nil
            }
            recordSemantic(.viewPresented, screen: .myPageReentry)
            recordTerminal(screen: .myPageReentry, imageSucceeded: imageSucceeded)
        }
    }

    private func recordSemantic(
        _ marker: PerformanceSemanticMarker,
        screen: ScreenUseCasePerformanceScreen
    ) {
        PerformanceSemanticSignpost.record(
            marker,
            scenario: screen.rawValue,
            variant: configuration.variant?.rawValue ?? "invalid"
        )
    }

    private func recordMarker(
        screen: ScreenUseCasePerformanceScreen,
        marker: String,
        phase: String
    ) {
        ScreenPerformanceMetricsRecorder.performanceIfEnabled.mark(
            screen: screen.rawValue,
            marker: marker
        )
        PerformanceMetricLog.emit(
            kind: "screen_cache",
            name: marker,
            attributes: ScreenCacheMeasurementRuntime.attributes(
                screen: screen,
                phase: phase
            )
        )
    }

    private func recordTerminal(
        screen: ScreenUseCasePerformanceScreen,
        imageSucceeded: Bool
    ) {
        var attributes: [String: String] = ScreenCacheMeasurementRuntime.attributes(
            screen: screen,
            phase: "measured"
        )
        attributes["image.terminal_result"] = imageSucceeded ? "success" : "failure"
        recordMarker(screen: screen, marker: "view_presented", phase: "measured")
        PerformanceMetricLog.emit(
            kind: "screen_cache",
            name: "ScreenCacheAutomationCompleted",
            attributes: attributes
        )
        ScreenUseCasePerformanceSignpost.recordAutomationCompleted(
            screen: screen,
            imageSucceeded: imageSucceeded
        )
    }

    private func postAfterYield(name: Notification.Name, object: Any? = nil) {
        Task { @MainActor in
            await Task.yield()
            NotificationCenter.default.post(name: name, object: object)
        }
    }

    private func beginMeasuredPhase(
        screen: ScreenUseCasePerformanceScreen,
        advanceByMs: Int = 90_000,
        action: @escaping @MainActor () -> Void
    ) {
        Task { @MainActor in
            do {
                try await ScreenCacheServerPhaseMarker.markMeasuredPhase(byMs: advanceByMs)
                ScreenUseCasePerformanceDomainBypassGate.activateIfNeeded()
                action()
            } catch {
                var attributes: [String: String] =
                    ScreenCacheMeasurementRuntime.attributes(screen: screen)
                attributes["error.type"] = String(describing: type(of: error))
                PerformanceMetricLog.emit(
                    kind: "screen_cache",
                    name: "ScreenCacheMeasuredPhaseFailed",
                    attributes: attributes
                )
            }
        }
    }
}

private enum ScreenCacheManualRecordingOperatorCue {
    static func ready() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func failure() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

enum ScreenCacheServerPhaseMarker {
    private struct RequestBody: Encodable {
        let runId: String
        let byMs: Int
    }

    static func markMeasuredPhase(
        byMs: Int = 90_000,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        session: URLSession = .shared
    ) async throws {
        guard let baseURLValue: String = environment[
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL"
        ],
        let runID: String = environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"],
        let baseURL: URL = URL(string: baseURLValue) else {
            throw URLError(.badURL)
        }

        let url: URL = baseURL
            .appendingPathComponent("__scenario")
            .appendingPathComponent("clock")
            .appendingPathComponent("advance")
        var request: URLRequest = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RequestBody(runId: runID, byMs: byMs))

        let (_, response): (Data, URLResponse) = try await session.data(for: request)
        guard let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }
}

enum ScreenUseCasePerformanceSignpost {
    private static let log: OSLog = OSLog(
        subsystem: "com.parkminseo.TnTTestingLab",
        category: .pointsOfInterest
    )

    static func beginDietJourney() -> OSSignpostID {
        begin(name: "ScreenCacheDietJourney", screen: .dietReentry)
    }

    static func endDietJourney(_ id: OSSignpostID) {
        end(name: "ScreenCacheDietJourney", id: id, screen: .dietReentry)
    }

    static func beginDietHomeReentry() -> OSSignpostID {
        begin(name: "ScreenCacheDietHomeReentry", screen: .dietReentry)
    }

    static func endDietHomeReentry(_ id: OSSignpostID) {
        end(name: "ScreenCacheDietHomeReentry", id: id, screen: .dietReentry)
    }

    static func beginDietDetailOpen() -> OSSignpostID {
        begin(name: "ScreenCacheDietDetailOpen", screen: .dietReentry)
    }

    static func endDietDetailOpen(_ id: OSSignpostID) {
        end(name: "ScreenCacheDietDetailOpen", id: id, screen: .dietReentry)
    }

    static func beginMyPageReentry() -> OSSignpostID {
        begin(name: "ScreenCacheMyPageReentry", screen: .myPageReentry)
    }

    static func endMyPageReentry(_ id: OSSignpostID) {
        end(name: "ScreenCacheMyPageReentry", id: id, screen: .myPageReentry)
    }

    static func recordAutomationCompleted(
        screen: ScreenUseCasePerformanceScreen,
        imageSucceeded: Bool
    ) {
        os_signpost(
            .event,
            log: log,
            name: "ScreenCacheAutomationCompleted",
            "screen=%{public}@ variant=%{public}@ run_id=%{public}@ image_success=%{public}@ thermal=%{public}@",
            screen.rawValue as NSString,
            ScreenCacheMeasurementRuntime.configuration.variant?.rawValue as NSString? ?? "invalid",
            ProcessInfo.processInfo.environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"] as NSString? ?? "missing",
            String(imageSucceeded) as NSString,
            ProcessInfo.processInfo.thermalState.screenCachePerformanceName as NSString
        )
    }

    private static func begin(
        name: StaticString,
        screen: ScreenUseCasePerformanceScreen
    ) -> OSSignpostID {
        let id: OSSignpostID = OSSignpostID(log: log)
        os_signpost(
            .begin,
            log: log,
            name: name,
            signpostID: id,
            "screen=%{public}@ variant=%{public}@ run_id=%{public}@ thermal=%{public}@",
            screen.rawValue as NSString,
            ScreenCacheMeasurementRuntime.configuration.variant?.rawValue as NSString? ?? "invalid",
            ProcessInfo.processInfo.environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"] as NSString? ?? "missing",
            ProcessInfo.processInfo.thermalState.screenCachePerformanceName as NSString
        )
        return id
    }

    private static func end(
        name: StaticString,
        id: OSSignpostID,
        screen: ScreenUseCasePerformanceScreen
    ) {
        os_signpost(
            .end,
            log: log,
            name: name,
            signpostID: id,
            "screen=%{public}@ variant=%{public}@ run_id=%{public}@ thermal=%{public}@",
            screen.rawValue as NSString,
            ScreenCacheMeasurementRuntime.configuration.variant?.rawValue as NSString? ?? "invalid",
            ProcessInfo.processInfo.environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"] as NSString? ?? "missing",
            ProcessInfo.processInfo.thermalState.screenCachePerformanceName as NSString
        )
    }
}

private extension ProcessInfo.ThermalState {
    var screenCachePerformanceName: String {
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
