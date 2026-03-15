//
//  PerformanceRepeatabilityTests.swift
//  PresentationTests
//
//  Created by 박민서 on 3/15/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

// swiftlint:disable file_length line_length function_parameter_count explicit_type_interface function_body_length

import Foundation
import XCTest
@testable import Data
@testable import Domain
@testable import Presentation

final class PerformanceRepeatabilityTests: XCTestCase {
    func test_performanceRepeatability_collectRepeatAndUiMarkerMetrics() async throws {
        #if !TNT_PERFORMANCE_REPEATABILITY
        throw XCTSkip("Build with -D TNT_PERFORMANCE_REPEATABILITY to run the performance repeatability measurement.")
        #else
        let environment: [String: String] = ProcessInfo.processInfo.environment
        let baseURL: URL = try requireRemoteURL(environment: environment, key: "TNT_PERFORMANCE_REPEATABILITY_BASE_URL")
        let trainerId: Int64 = try requireRemoteInt64(
            environment: environment,
            key: "TNT_PERFORMANCE_REPEATABILITY_TRAINER_ID"
        )
        let outputURL: URL = URL(fileURLWithPath: environment["TNT_PERFORMANCE_REPEATABILITY_OUTPUT"] ?? "/tmp/tnt-performance-repeatability.json")
        let runId: String = environment["TNT_PERFORMANCE_REPEATABILITY_RUN_ID"] ?? "performance-repeatability-\(UUID().uuidString)"
        let iterationCount: Int = Int(environment["TNT_PERFORMANCE_REPEATABILITY_ITERATION_COUNT"] ?? "5") ?? 5
        let rootDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TnTPerformanceRepeatability", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: rootDirectory)
        }

        let controller: RepeatabilityScenarioController = RepeatabilityScenarioController(baseURL: baseURL)
        let descriptors: [PerformanceRepeatabilityFlowDescriptor] = [.trainerHome, .traineeDietDetail, .myPageProfile]
        var iterations: [RepeatabilityIteration] = []

        for iteration in 1...iterationCount {
            let iterationRunId: String = "\(runId)-i\(iteration)"
            let iterationRootDirectory: URL = rootDirectory.appendingPathComponent("iteration-\(iteration)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: iterationRootDirectory, withIntermediateDirectories: true)
                try await controller.createRun(runId: iterationRunId)
                var flows: [RepeatabilityFlowMeasurement] = []
                for descriptor in descriptors {
                    flows.append(
                        try await measureRealisticFlow(
                            descriptor,
                            baseURL: baseURL,
                            runId: iterationRunId,
                            rootDirectory: iterationRootDirectory,
                            controller: controller,
                            trainerId: trainerId
                        )
                    )
                }
                iterations.append(
                    .init(
                        index: iteration,
                        runId: iterationRunId,
                        status: .success,
                        failureMessage: nil,
                        flows: flows
                    )
                )
            } catch {
                iterations.append(
                    .init(
                        index: iteration,
                        runId: iterationRunId,
                        status: .failed,
                        failureMessage: String(describing: error),
                        flows: []
                    )
                )
            }
        }

        let aggregates: [RepeatabilityFlowAggregate] = RepeatabilityFlowAggregate.make(
            descriptors: descriptors,
            iterations: iterations,
            expectedIterationCount: iterationCount
        )
        let result: RepeatabilityReport = .init(
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            baseURL: baseURL.absoluteString,
            simulator: environment["SIMULATOR_DEVICE_NAME"] ?? "unknown",
            runId: runId,
            profile: "realistic-repeat-confidence",
            scenario: PerformanceRepeatabilityScenario.naturalRemote,
            expectedIterationCount: iterationCount,
            successfulIterationCount: iterations.filter { $0.status == .success }.count,
            statisticsValid: iterations.allSatisfy { $0.status == .success },
            iterations: iterations,
            aggregates: aggregates,
            traceEvidence: RepeatabilityTraceEvidence.hostSideFallback,
            notes: [
                "반복 측정은 단일 run 수치를 대체하지 않고, 같은 현실형 서버 조건에서 재현성과 p50/p95를 보강한다.",
                "UI marker latency는 화면 reducer에 심은 appear/content_ready 기준과 같은 의미의 harness marker로 수집한다. 픽셀 렌더링 FPS는 Instruments에서 따로 측정한다.",
                "xctrace는 iOS XCTest 프로세스 내부에서 실행하지 않고 host-side 보조 측정 또는 fallback evidence로 분리한다."
            ]
        )

        let encoder: JSONEncoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(result).write(to: outputURL, options: .atomic)
        print("TNT_PERFORMANCE_REPEATABILITY_OUTPUT \(outputURL.path)")

        XCTAssertEqual(iterations.count, iterationCount)
        XCTAssertTrue(iterations.allSatisfy { $0.status == .success }, "All iterations must succeed before aggregate statistics are trusted: \(iterations)")
        XCTAssertEqual(aggregates.count, descriptors.count)
        for aggregate in aggregates {
            XCTAssertEqual(aggregate.successfulIterationCount, iterationCount)
            XCTAssertEqual(aggregate.sameSessionWarmApiRequestCount.values, Array(repeating: 0, count: iterationCount))
            XCTAssertEqual(aggregate.relaunchDiskWarmApiRequestCount.values, Array(repeating: 0, count: iterationCount))
            XCTAssertEqual(aggregate.sameSessionWarmImageNetworkRequestCount.values, Array(repeating: 0, count: iterationCount))
            XCTAssertEqual(aggregate.relaunchDiskWarmImageNetworkRequestCount.values, Array(repeating: 0, count: iterationCount))
            XCTAssertTrue(aggregate.coldBaselineApiRequestCount.values.allSatisfy { $0 > 0 })
            XCTAssertTrue(aggregate.relaunchDiskWarmImageDiskHitCount.values.allSatisfy { $0 > 0 })
            XCTAssertTrue(aggregate.sameSessionWarmUiMarkerLatencyMs.values.allSatisfy { $0 >= 0 })
            XCTAssertTrue(aggregate.relaunchDiskWarmUiMarkerLatencyMs.values.allSatisfy { $0 >= 0 })
        }
        #endif
    }
}

#if TNT_PERFORMANCE_REPEATABILITY
private extension PerformanceRepeatabilityTests {

    func requireRemoteURL(environment: [String: String], key: String) throws -> URL {
        guard let rawValue: String = environment[key], !rawValue.isEmpty else {
            throw XCTSkip("Set \(key) to run remote performance measurement.")
        }
        return try XCTUnwrap(URL(string: rawValue), "Invalid \(key): \(rawValue)")
    }

    func requireRemoteInt64(environment: [String: String], key: String) throws -> Int64 {
        guard let rawValue: String = environment[key], !rawValue.isEmpty else {
            throw XCTSkip("Set \(key) to run remote performance measurement.")
        }
        return try XCTUnwrap(Int64(rawValue), "Invalid remote trainer id: \(rawValue)")
    }

    func measureRealisticFlow(
        _ descriptor: PerformanceRepeatabilityFlowDescriptor,
        baseURL: URL,
        runId: String,
        rootDirectory: URL,
        controller: RepeatabilityScenarioController,
        trainerId: Int64
    ) async throws -> RepeatabilityFlowMeasurement {
        let harness: PerformanceRepeatabilityFlowHarness = makeRealisticHarness(
            baseURL: baseURL,
            rootDirectory: rootDirectory,
            flowName: descriptor.id,
            runId: runId
        )

        let coldBaseline: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "cold-baseline",
            name: "Cold baseline",
            runId: runId,
            controller: controller,
            harness: harness,
            screen: descriptor.screenMarker
        ) {
            try await runRealisticFlow(descriptor, baseURL: baseURL, harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        let immediateWarmGuard: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "immediate-fresh-hit",
            name: "Immediate warm guard",
            runId: runId,
            controller: controller,
            harness: harness,
            screen: descriptor.screenMarker
        ) {
            try await runRealisticFlow(descriptor, baseURL: baseURL, harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        let sameSessionWarm: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "same-session-warm",
            name: "Eligible repeat within freshness window",
            runId: runId,
            controller: controller,
            harness: harness,
            screen: descriptor.screenMarker
        ) {
            try await runRealisticFlow(descriptor, baseURL: baseURL, harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        let relaunchHarness: PerformanceRepeatabilityFlowHarness = makeRealisticHarness(
            baseURL: baseURL,
            rootDirectory: rootDirectory,
            flowName: descriptor.id,
            runId: runId
        )
        let relaunchDiskWarm: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "relaunch-disk-warm",
            name: "App relaunch disk warm",
            runId: runId,
            controller: controller,
            harness: relaunchHarness,
            screen: descriptor.screenMarker
        ) {
            try await runRealisticFlow(descriptor, baseURL: baseURL, harness: relaunchHarness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        return .init(
            id: descriptor.id,
            name: descriptor.name,
            userFlow: descriptor.userFlow,
            coldBaseline: coldBaseline,
            immediateWarmGuard: immediateWarmGuard,
            sameSessionWarm: sameSessionWarm,
            relaunchDiskWarm: relaunchDiskWarm
        )
    }

    func measurePolicyGuards(
        baseURL: URL,
        runId: String,
        rootDirectory: URL,
        controller: RepeatabilityScenarioController,
        trainerId: Int64
    ) async throws -> [RepeatabilityPolicyGuardMeasurement] {
        let flow: PerformanceRepeatabilityFlowDescriptor = .myPageProfile
        let harness: PerformanceRepeatabilityFlowHarness = makeRealisticHarness(
            baseURL: baseURL,
            rootDirectory: rootDirectory,
            flowName: "my-page-policy-guard",
            runId: runId
        )

        let noCacheColdGuard: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "no-cache-cold",
            name: "No cache cold guard",
            runId: runId,
            controller: controller,
            harness: harness
        ) {
            try await runRealisticFlow(flow, baseURL: baseURL, harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        let immediateWarmGuard: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "immediate-fresh-hit",
            name: "Immediate fresh hit guard",
            runId: runId,
            controller: controller,
            harness: harness
        ) {
            try await runRealisticFlow(flow, baseURL: baseURL, harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        let eligibleRevisitGuard: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "eligible-revisit-fresh-hit",
            name: "Eligible revisit fresh hit guard",
            runId: runId,
            controller: controller,
            harness: harness
        ) {
            try await runRealisticFlow(flow, baseURL: baseURL, harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        let mutationRepository: UserRepositoryImpl = makeUserRepository(harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId)
        try await mutationRepository.putMyInfo(
            .init(removeImage: false, memberType: .trainer, name: "캐시 정책 검증")
        )
        let mutationInvalidation: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "mutation-invalidation",
            name: "Mutation invalidation guard",
            runId: runId,
            controller: controller,
            harness: harness
        ) {
            try await runRealisticFlow(flow, baseURL: baseURL, harness: harness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }

        try await controller.setFailure(runId: runId, resource: "member-profile", mode: "500")
        let staleHarness: PerformanceRepeatabilityFlowHarness = makeRealisticHarness(
            baseURL: baseURL,
            rootDirectory: rootDirectory,
            flowName: "my-page-policy-guard",
            runId: runId,
            cacheFreshTimeInterval: -1
        )
        let boundedStaleFallback: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "bounded-stale-fallback",
            name: "Stale fallback inside fallback window guard",
            runId: runId,
            controller: controller,
            harness: staleHarness
        ) {
            try await runRealisticFlow(flow, baseURL: baseURL, harness: staleHarness, sessionId: PerformanceRepeatabilityConstants.primarySessionId, trainerId: trainerId)
        }
        try await controller.setFailure(runId: runId, resource: "member-profile", mode: "none")

        try await controller.userSwitch(runId: runId, memberType: "TRAINEE", sessionId: PerformanceRepeatabilityConstants.switchedSessionId)
        let switchedHarness: PerformanceRepeatabilityFlowHarness = makeRealisticHarness(
            baseURL: baseURL,
            rootDirectory: rootDirectory,
            flowName: "my-page-policy-guard",
            runId: runId
        )
        let sessionNamespaceIsolation: RepeatabilityPassMeasurement = try await measureScenarioPass(
            id: "session-namespace-isolation",
            name: "User switch namespace isolation guard",
            runId: runId,
            controller: controller,
            harness: switchedHarness
        ) {
            try await runRealisticFlow(flow, baseURL: baseURL, harness: switchedHarness, sessionId: PerformanceRepeatabilityConstants.switchedSessionId, trainerId: trainerId)
        }

        return [
            .init(id: "no-cache-cold", scenario: "cold start has no reusable cache", pass: noCacheColdGuard, expected: "fresh_miss + network_refresh", passed: noCacheColdGuard.pass.repositoryCacheOutcomes["fresh_miss", default: 0] > 0 && noCacheColdGuard.pass.repositoryCacheOutcomes["network_refresh", default: 0] > 0),
            .init(id: "immediate-fresh-hit", scenario: "immediate warm uses fresh cache", pass: immediateWarmGuard, expected: "fresh_hit and zero API", passed: immediateWarmGuard.pass.repositoryCacheOutcomes["fresh_hit", default: 0] > 0 && immediateWarmGuard.pass.apiRequestCount == 0),
            .init(id: "eligible-revisit-fresh-hit", scenario: "eligible revisit inside TTL uses fresh cache", pass: eligibleRevisitGuard, expected: "fresh_hit and zero API", passed: eligibleRevisitGuard.pass.repositoryCacheOutcomes["fresh_hit", default: 0] > 0 && eligibleRevisitGuard.pass.apiRequestCount == 0),
            .init(id: "mutation-invalidation", scenario: "mutation invalidates MyPage cache", pass: mutationInvalidation, expected: "fresh_miss + network_refresh after PUT", passed: mutationInvalidation.pass.repositoryCacheOutcomes["fresh_miss", default: 0] > 0 && mutationInvalidation.pass.repositoryCacheOutcomes["network_refresh", default: 0] > 0),
            .init(id: "bounded-stale-fallback", scenario: "server 500 inside stale window falls back to bounded stale cache", pass: boundedStaleFallback, expected: "stale_fallback", passed: boundedStaleFallback.pass.repositoryCacheOutcomes["stale_fallback", default: 0] > 0),
            .init(id: "session-namespace-isolation", scenario: "different session namespace does not reuse previous user cache", pass: sessionNamespaceIsolation, expected: "fresh_miss + network_refresh for switched session", passed: sessionNamespaceIsolation.pass.repositoryCacheOutcomes["fresh_miss", default: 0] > 0 && sessionNamespaceIsolation.pass.repositoryCacheOutcomes["network_refresh", default: 0] > 0)
        ]
    }

    func measureScenarioPass(
        id: String,
        name: String,
        runId: String,
        controller: RepeatabilityScenarioController,
        harness: PerformanceRepeatabilityFlowHarness,
        screen: String = "unknown",
        operation: () async throws -> Void
    ) async throws -> RepeatabilityPassMeasurement {
        try await controller.resetMetrics(runId: runId)
        let pass: RepeatabilityFlowPass = try await harness.measurePass(name: name, screen: screen, operation: operation)
        let serverMetrics: RepeatabilityServerMetricsSnapshot = try await controller.fetchMetrics(runId: runId)
        return .init(
            id: id,
            name: name,
            pass: pass,
            serverSummary: serverMetrics.summary,
            resourceVersions: serverMetrics.scenario.resources,
            resourceFailures: serverMetrics.scenario.resourceFailures,
            serverRequestSample: Array(serverMetrics.requests.prefix(12))
        )
    }

    func runRealisticFlow(
        _ descriptor: PerformanceRepeatabilityFlowDescriptor,
        baseURL: URL,
        harness: PerformanceRepeatabilityFlowHarness,
        sessionId: String,
        trainerId: Int64
    ) async throws {
        switch descriptor {
        case .trainerHome:
            let repository: TrainerRepositoryImpl = makeTrainerRepository(harness: harness, sessionId: sessionId)
            _ = try await repository.getMonthlyLessonList(year: 2026, month: 7)
            _ = try await repository.getDateSessionList(date: "2026-03-24")
            let active: GetActiveTraineesListResEntity = try await repository.getActiveTraineesList()
            let traineeId: Int = try XCTUnwrap(active.trainees.first?.id, "Remote Repeatability trainer home scenario must include at least one active trainee.")
            let connected: ConnectedTraineeInfoEntity = try await repository.getConnectedTraineeInfo(trainerId: trainerId, traineeId: Int64(traineeId))
            let urls: [URL] = active.trainees.prefix(2).compactMap { imageURL($0.profileImageUrl, baseURL: baseURL) } + [connected.traineeProfile.imageUrl].compactMap { imageURL($0, baseURL: baseURL) }
            try await loadImages(urls, pipeline: harness.imagePipeline)

        case .traineeDietDetail:
            let repository: TraineeRepositoryImpl = makeTraineeRepository(harness: harness, sessionId: sessionId)
            _ = try await repository.getActiveDateList(startDate: "2026-03-01", endDate: "2026-03-30")
            let activeDateDetail: TraineeActiveDateDetailEntity = try await repository.getActiveDateDetail(date: "2026-03-24")
            let dietId: Int = try XCTUnwrap(activeDateDetail.records.first?.id, "Remote Repeatability trainee diet scenario must include at least one diet record.")
            let detail: RecordListItemEntity = try await repository.getDietRecordDetail(dietId: dietId)
            try await loadImages([detail.imageUrl].compactMap { imageURL($0, baseURL: baseURL) }, pipeline: harness.imagePipeline)

        case .myPageProfile:
            let repository: UserRepositoryImpl = makeUserRepository(harness: harness, sessionId: sessionId)
            let myPage: UserMyPageEntity = try await repository.getMyPageInfo()
            try await loadImages([imageURL(myPage.profileImageUrl, baseURL: baseURL)].compactMap { $0 }, pipeline: harness.imagePipeline)
        }
    }

    func makeRealisticHarness(
        baseURL: URL,
        rootDirectory: URL,
        flowName: String,
        runId: String,
        cacheFreshTimeInterval: TimeInterval = 60 * 5,
        cacheStaleFallbackTimeInterval: TimeInterval = 60 * 60 * 24
    ) -> PerformanceRepeatabilityFlowHarness {
        let networkRecorder: RepeatabilityNetworkRecorder = RepeatabilityNetworkRecorder()
        let repositoryCacheRecorder: RepeatabilityCacheRecorder = RepeatabilityCacheRecorder()
        let imageMetricsRecorder: RepeatabilityImageRecorder = RepeatabilityImageRecorder()
        let imageCacheDirectory: URL = rootDirectory.appendingPathComponent("\(flowName)-image", isDirectory: true)
        return PerformanceRepeatabilityFlowHarness(
            domainCacheDirectory: rootDirectory.appendingPathComponent("\(flowName)-domain", isDirectory: true),
            imagePipeline: RemoteImagePipeline(
                diskStore: .live(baseDirectory: imageCacheDirectory),
                metricsRecorder: imageMetricsRecorder.recorder
            ),
            networkService: RepeatabilityNetworkService(
                baseURL: baseURL,
                runId: runId,
                networkRecorder: networkRecorder
            ),
            networkRecorder: networkRecorder,
            repositoryCacheRecorder: repositoryCacheRecorder,
            imageMetricsRecorder: imageMetricsRecorder,
            cacheFreshTimeInterval: cacheFreshTimeInterval,
            cacheStaleFallbackTimeInterval: cacheStaleFallbackTimeInterval
        )
    }

    func makeTrainerRepository(harness: PerformanceRepeatabilityFlowHarness, sessionId: String) -> TrainerRepositoryImpl {
        TrainerRepositoryImpl(
            networkService: harness.networkService,
            cacheStore: TrainerDomainCacheStore(baseDirectory: harness.domainCacheDirectory),
            sessionTokenClient: .init(readSessionId: { sessionId }),
            cacheMetricsRecorder: harness.repositoryCacheRecorder.recorder,
            cacheFreshTimeInterval: harness.cacheFreshTimeInterval,
            cacheStaleFallbackTimeInterval: harness.cacheStaleFallbackTimeInterval
        )
    }

    func makeTraineeRepository(harness: PerformanceRepeatabilityFlowHarness, sessionId: String) -> TraineeRepositoryImpl {
        TraineeRepositoryImpl(
            networkService: harness.networkService,
            cacheStore: TraineeDomainCacheStore(baseDirectory: harness.domainCacheDirectory),
            sessionTokenClient: .init(readSessionId: { sessionId }),
            cacheMetricsRecorder: harness.repositoryCacheRecorder.recorder,
            cacheFreshTimeInterval: harness.cacheFreshTimeInterval,
            cacheStaleFallbackTimeInterval: harness.cacheStaleFallbackTimeInterval
        )
    }

    func makeUserRepository(harness: PerformanceRepeatabilityFlowHarness, sessionId: String) -> UserRepositoryImpl {
        UserRepositoryImpl(
            networkService: harness.networkService,
            cacheStore: UserDomainCacheStore(baseDirectory: harness.domainCacheDirectory),
            sessionTokenClient: .init(readSessionId: { sessionId }),
            cacheMetricsRecorder: harness.repositoryCacheRecorder.recorder,
            cacheFreshTimeInterval: harness.cacheFreshTimeInterval,
            cacheStaleFallbackTimeInterval: harness.cacheStaleFallbackTimeInterval
        )
    }

    func imageURL(_ value: String?, baseURL: URL) -> URL? {
        guard let value, !value.isEmpty else { return nil }
        if let absolute: URL = URL(string: value), absolute.scheme != nil {
            return absolute
        }
        return URL(string: value, relativeTo: baseURL)?.absoluteURL
    }

    func loadImages(_ urls: [URL], pipeline: RemoteImagePipeline) async throws {
        var seen: Set<String> = []
        for url in urls where seen.insert(url.absoluteString).inserted {
            _ = try await pipeline.image(for: url)
        }
    }
}

private enum PerformanceRepeatabilityConstants {
    static let primarySessionId: String = "performance-repeatability-session"
    static let switchedSessionId: String = "performance-repeatability-switched-session"
}

private enum PerformanceRepeatabilityFlowDescriptor {
    case trainerHome
    case traineeDietDetail
    case myPageProfile

    var id: String {
        switch self {
        case .trainerHome:
            return "trainer-home"
        case .traineeDietDetail:
            return "trainee-diet-detail"
        case .myPageProfile:
            return "my-page-profile"
        }
    }

    var name: String {
        switch self {
        case .trainerHome:
            return "Trainer Home repeat entry"
        case .traineeDietDetail:
            return "Trainee diet detail repeat entry"
        case .myPageProfile:
            return "MyPage profile repeat entry"
        }
    }

    var screenMarker: String {
        switch self {
        case .trainerHome:
            return "trainer_home"
        case .traineeDietDetail:
            return "trainee_diet_record_detail"
        case .myPageProfile:
            return "my_page_profile"
        }
    }

    var userFlow: String {
        switch self {
        case .trainerHome:
            return "트레이너가 홈에 재진입해 월간 수업 요약, 당일 수업, 활성 회원, 연결 회원 프로필 이미지를 다시 확인하는 흐름"
        case .traineeDietDetail:
            return "트레이니가 식단 달력에서 같은 날짜와 식단 상세로 재진입해 기록 이미지까지 다시 보는 흐름"
        case .myPageProfile:
            return "마이페이지에 재진입해 회원 정보와 프로필 이미지를 다시 확인하는 흐름"
        }
    }
}

private struct PerformanceRepeatabilityFlowHarness {
    let domainCacheDirectory: URL
    let imagePipeline: RemoteImagePipeline
    let networkService: any NetworkServing
    let networkRecorder: RepeatabilityNetworkRecorder
    let repositoryCacheRecorder: RepeatabilityCacheRecorder
    let imageMetricsRecorder: RepeatabilityImageRecorder
    let cacheFreshTimeInterval: TimeInterval
    let cacheStaleFallbackTimeInterval: TimeInterval

    func measurePass(
        name: String,
        screen: String,
        operation: () async throws -> Void
    ) async throws -> RepeatabilityFlowPass {
        networkRecorder.reset()
        repositoryCacheRecorder.reset()
        imageMetricsRecorder.reset()

        let startedAt: UInt64 = DispatchTime.now().uptimeNanoseconds
        try await operation()
        let elapsedMs: Int = Int((DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000)

        let networkEvents: [NetworkObservationEvent] = networkRecorder.events()
        let repositoryEvents: [RepositoryCacheMetricEvent] = repositoryCacheRecorder.events()
        let imageEvents: [RemoteImageMetricEvent] = imageMetricsRecorder.events()

        return RepeatabilityFlowPass(
            name: name,
            timeToContentMs: elapsedMs,
            uiMarkerLatency: .init(
                screen: screen,
                appearMarker: "appear",
                contentReadyMarker: "content_ready",
                latencyMs: elapsedMs,
                source: "measurement-harness-screen-marker",
                note: "Reducer marker와 같은 appear → content_ready 의미로 수집한 테스트 harness latency"
            ),
            apiRequestCount: networkEvents.successCount,
            apiFailureCount: networkEvents.failureCount,
            apiResponseBytes: networkEvents.responseBytes,
            imageRequestCount: imageEvents.networkSuccessCount + imageEvents.memoryHitCount + imageEvents.diskHitCount,
            imageNetworkRequestCount: imageEvents.networkSuccessCount,
            imageResponseBytes: imageEvents.responseBytes,
            repositoryCacheOutcomes: repositoryEvents.outcomeCounts,
            imageSources: imageEvents.sourceCounts,
            imageLatencyMs: imageEvents.latencyValues
        )
    }
}

private final class RepeatabilityNetworkService: NetworkServing {
    private let baseURL: URL
    private let runId: String
    private let networkRecorder: RepeatabilityNetworkRecorder
    private let session: URLSession
    private let decoder: JSONDecoder

    init(
        baseURL: URL,
        runId: String,
        networkRecorder: RepeatabilityNetworkRecorder,
        session: URLSession = .shared,
        decoder: JSONDecoder = JSONDecoder()
    ) {
        self.baseURL = baseURL
        self.runId = runId
        self.networkRecorder = networkRecorder
        self.session = session
        self.decoder = decoder
    }

    func request<T: Decodable>(_ target: TargetType, decodingType: T.Type) async throws -> T {
        var request: URLRequest = URLRequest(url: url(for: target))
        request.httpMethod = target.method.rawValue
        target.headers?.forEach { key, value in
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let userTarget: UserTargetType = target as? UserTargetType,
           case let .putMyInfo(entity) = userTarget {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(
                withJSONObject: [
                    "memberType": entity.memberType.englishName,
                    "name": entity.name,
                    "removeImage": entity.removeImage
                ],
                options: []
            )
        } else {
            request = try target.task.configureURLRequest(request)
        }
        request.url = request.url.map(appendingRunId)

        let attributes: [String: String] = [
            "http.method": target.method.rawValue,
            "url.host": baseURL.host ?? "",
            "url.path_template": pathPrefix(for: target) + RepeatabilityPathSanitizer.sanitized(target.path)
        ]
        networkRecorder.record(.init(name: "network.request.start", attributes: attributes))

        let (data, response): (Data, URLResponse) = try await session.data(for: request)
        if let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            var failureAttributes: [String: String] = attributes
            let responseBody: String = String(data: data, encoding: .utf8) ?? ""
            failureAttributes["http.status_code"] = String(httpResponse.statusCode)
            failureAttributes["response.body_bytes"] = String(data.count)
            failureAttributes["response.body"] = responseBody
            networkRecorder.record(.init(name: "network.request.failure", attributes: failureAttributes))
            print("TNT_PERFORMANCE_REPEATABILITY_NETWORK_FAILURE status=\(httpResponse.statusCode) body=\(responseBody)")
            throw NetworkError.from(statusCode: httpResponse.statusCode, message: responseBody)
        }

        var successAttributes: [String: String] = attributes
        successAttributes["response.body_bytes"] = String(data.count)
        networkRecorder.record(.init(name: "network.request.success", attributes: successAttributes))
        return try decoder.decode(T.self, from: data)
    }

    private func url(for target: TargetType) -> URL {
        let prefix: String = pathPrefix(for: target).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path: String = target.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var url: URL = baseURL
        if !prefix.isEmpty {
            url.appendPathComponent(prefix)
        }
        if !path.isEmpty {
            url.appendPathComponent(path)
        }
        return url
    }

    private func appendingRunId(to url: URL) -> URL {
        guard var components: URLComponents = URLComponents(
            url: url,
            resolvingAgainstBaseURL: false
        ) else {
            return url
        }
        var queryItems: [URLQueryItem] = components.queryItems ?? []
        queryItems.removeAll { $0.name == "runId" }
        queryItems.append(URLQueryItem(name: "runId", value: runId))
        components.queryItems = queryItems
        return components.url ?? url
    }

    private func pathPrefix(for target: TargetType) -> String {
        switch target {
        case is TrainerTargetType:
            return "/trainers"
        case is TraineeTargetType:
            return "/trainees"
        default:
            return ""
        }
    }
}

private final class RepeatabilityScenarioController {
    private let baseURL: URL
    private let session: URLSession
    private let decoder: JSONDecoder

    init(baseURL: URL, session: URLSession = .shared, decoder: JSONDecoder = JSONDecoder()) {
        self.baseURL = baseURL
        self.session = session
        self.decoder = decoder
    }

    func createRun(runId: String) async throws {
        try await postJSON(
            path: "__scenario",
            body: [
                "runId": runId,
                "profile": "realistic-repeat",
                "seed": runId,
                "cacheProfile": "natural",
                "memberType": "TRAINER",
                "failureMode": "none",
                "errorRate": 0,
                "apiDelayMinMs": 120,
                "apiDelayMaxMs": 650,
                "imageDelayMinMs": 250,
                "imageDelayMaxMs": 1200,
                "imageChunkDelayMs": 0
            ]
        )
    }

    func resetMetrics(runId: String) async throws {
        try await postJSON(path: "__metrics/reset", body: ["runId": runId])
    }

    func fetchMetrics(runId: String) async throws -> RepeatabilityServerMetricsSnapshot {
        var components: URLComponents = try XCTUnwrap(URLComponents(url: baseURL.appendingPathComponent("__metrics"), resolvingAgainstBaseURL: false))
        components.queryItems = [URLQueryItem(name: "runId", value: runId)]
        let url: URL = try XCTUnwrap(components.url)
        let (data, response): (Data, URLResponse) = try await session.data(from: url)
        try validate(response: response, data: data)
        return try decoder.decode(RepeatabilityServerMetricsSnapshot.self, from: data)
    }

    func setFailure(runId: String, resource: String, mode: String) async throws {
        try await postJSON(path: "__scenario/failure", body: ["runId": runId, "resource": resource, "mode": mode])
    }

    func userSwitch(runId: String, memberType: String, sessionId: String) async throws {
        try await postJSON(path: "__scenario/user-switch", body: ["runId": runId, "memberType": memberType, "sessionId": sessionId])
    }

    private func postJSON(path: String, body: [String: Any]) async throws {
        var request: URLRequest = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        let (data, response): (Data, URLResponse) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            let body: String = String(data: data, encoding: .utf8) ?? ""
            XCTFail("Repeatability server returned non-2xx response: \(body)")
            throw URLError(.badServerResponse)
        }
    }
}

private enum RepeatabilityPathSanitizer {
    static func sanitized(_ path: String) -> String {
        let hasLeadingSlash: Bool = path.hasPrefix("/")
        let segments: [String] = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { segment in
                let value: String = String(segment)
                if Int(value) != nil || value.contains(where: { $0.isNumber }) {
                    return "{value}"
                }
                return value
            }
        let joined: String = segments.joined(separator: "/")
        return hasLeadingSlash ? "/\(joined)" : joined
    }
}

private final class RepeatabilityNetworkRecorder: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private var recordedEvents: [NetworkObservationEvent] = []

    func record(_ event: NetworkObservationEvent) {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.append(event)
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.removeAll()
    }

    func events() -> [NetworkObservationEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }
}

private final class RepeatabilityCacheRecorder: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private var recordedEvents: [RepositoryCacheMetricEvent] = []

    var recorder: RepositoryCacheMetricsRecorder {
        .init { [weak self] event in
            self?.record(event)
        }
    }

    func record(_ event: RepositoryCacheMetricEvent) {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.append(event)
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.removeAll()
    }

    func events() -> [RepositoryCacheMetricEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }
}

private final class RepeatabilityImageRecorder: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private var recordedEvents: [RemoteImageMetricEvent] = []

    var recorder: RemoteImageMetricsRecorder {
        .init { [weak self] event in
            self?.record(event)
        }
    }

    func record(_ event: RemoteImageMetricEvent) {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.append(event)
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.removeAll()
    }

    func events() -> [RemoteImageMetricEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }
}

private extension Array where Element == NetworkObservationEvent {
    var successCount: Int { filter { $0.name == "network.request.success" }.count }
    var failureCount: Int { filter { $0.name == "network.request.failure" }.count }
    var responseBytes: Int { compactMap { $0.attributes["response.body_bytes"].flatMap(Int.init) }.reduce(0, +) }
}

private extension Array where Element == RepositoryCacheMetricEvent {
    var outcomeCounts: [String: Int] {
        reduce(into: [:]) { result, event in
            result[event.outcome, default: 0] += 1
        }
    }
}

private extension Array where Element == RemoteImageMetricEvent {
    var networkSuccessCount: Int { filter { $0.name == "image.request.success" }.count }
    var memoryHitCount: Int { filter { $0.attributes["cache.source"] == "memory" }.count }
    var diskHitCount: Int { filter { $0.attributes["cache.source"] == "disk" }.count }
    var responseBytes: Int { compactMap { $0.attributes["response.body_bytes"].flatMap(Int.init) }.reduce(0, +) }
    var sourceCounts: [String: Int] {
        reduce(into: [:]) { result, event in
            if let source: String = event.attributes["cache.source"] {
                result[source, default: 0] += 1
            }
        }
    }
    var latencyValues: [Int] { compactMap { $0.attributes["duration_ms"].flatMap(Int.init) } }
}

private struct RepeatabilityScenarioReport: Encodable {
    let generatedAt: String
    let baseURL: String
    let simulator: String
    let runId: String
    let profile: String
    let scenario: PerformanceRepeatabilityScenario
    let flows: [RepeatabilityFlowMeasurement]
    let policyGuards: [RepeatabilityPolicyGuardMeasurement]
    let followUps: [String]
}

private struct PerformanceRepeatabilityScenario: Encodable {
    let cacheProfile: String
    let apiDelayMs: String
    let imageDelayMs: String
    let errorRate: Double
    let failureMode: String

    static let naturalRemote: PerformanceRepeatabilityScenario = .init(
        cacheProfile: "natural",
        apiDelayMs: "120-650",
        imageDelayMs: "250-1200",
        errorRate: 0,
        failureMode: "none"
    )
}

private struct RepeatabilityReport: Encodable {
    let generatedAt: String
    let baseURL: String
    let simulator: String
    let runId: String
    let profile: String
    let scenario: PerformanceRepeatabilityScenario
    let expectedIterationCount: Int
    let successfulIterationCount: Int
    let statisticsValid: Bool
    let iterations: [RepeatabilityIteration]
    let aggregates: [RepeatabilityFlowAggregate]
    let traceEvidence: RepeatabilityTraceEvidence
    let notes: [String]
}

private enum RepeatabilityIterationStatus: String, Encodable {
    case success
    case failed
}

private struct RepeatabilityIteration: Encodable {
    let index: Int
    let runId: String
    let status: RepeatabilityIterationStatus
    let failureMessage: String?
    let flows: [RepeatabilityFlowMeasurement]
}

private struct RepeatabilityFlowAggregate: Encodable {
    let id: String
    let name: String
    let userFlow: String
    let expectedIterationCount: Int
    let successfulIterationCount: Int
    let coldBaselineTimeToContentMs: RepeatabilityMetricStats
    let sameSessionWarmTimeToContentMs: RepeatabilityMetricStats
    let relaunchDiskWarmTimeToContentMs: RepeatabilityMetricStats
    let coldBaselineApiRequestCount: RepeatabilityMetricStats
    let sameSessionWarmApiRequestCount: RepeatabilityMetricStats
    let relaunchDiskWarmApiRequestCount: RepeatabilityMetricStats
    let coldBaselineApiResponseBytes: RepeatabilityMetricStats
    let sameSessionWarmApiResponseBytes: RepeatabilityMetricStats
    let relaunchDiskWarmApiResponseBytes: RepeatabilityMetricStats
    let coldBaselineImageNetworkRequestCount: RepeatabilityMetricStats
    let sameSessionWarmImageNetworkRequestCount: RepeatabilityMetricStats
    let relaunchDiskWarmImageNetworkRequestCount: RepeatabilityMetricStats
    let coldBaselineImageResponseBytes: RepeatabilityMetricStats
    let sameSessionWarmImageResponseBytes: RepeatabilityMetricStats
    let relaunchDiskWarmImageResponseBytes: RepeatabilityMetricStats
    let relaunchDiskWarmImageDiskHitCount: RepeatabilityMetricStats
    let sameSessionWarmUiMarkerLatencyMs: RepeatabilityMetricStats
    let relaunchDiskWarmUiMarkerLatencyMs: RepeatabilityMetricStats
    let sameSessionWarmMedianTimeToContentReductionPercent: Double
    let relaunchDiskWarmMedianTimeToContentReductionPercent: Double
    let sameSessionWarmMedianApiRequestReductionPercent: Double
    let relaunchDiskWarmMedianApiRequestReductionPercent: Double
    let sameSessionWarmMedianApiByteReductionPercent: Double
    let relaunchDiskWarmMedianApiByteReductionPercent: Double
    let sameSessionWarmMedianImageNetworkRequestReductionPercent: Double
    let relaunchDiskWarmMedianImageNetworkRequestReductionPercent: Double
    let sameSessionWarmMedianImageByteReductionPercent: Double
    let relaunchDiskWarmMedianImageByteReductionPercent: Double

    static func make(
        descriptors: [PerformanceRepeatabilityFlowDescriptor],
        iterations: [RepeatabilityIteration],
        expectedIterationCount: Int
    ) -> [RepeatabilityFlowAggregate] {
        descriptors.map { descriptor in
            let flows: [RepeatabilityFlowMeasurement] = iterations.compactMap { iteration in
                iteration.flows.first { $0.id == descriptor.id }
            }
            let coldBaselinePasses: [RepeatabilityFlowPass] = flows.map { $0.coldBaseline.pass }
            let sameSessionWarmPasses: [RepeatabilityFlowPass] = flows.map { $0.sameSessionWarm.pass }
            let relaunchDiskWarmPasses: [RepeatabilityFlowPass] = flows.map { $0.relaunchDiskWarm.pass }

            let coldBaselineTime: RepeatabilityMetricStats = .init(coldBaselinePasses.map(\.timeToContentMs))
            let sameSessionWarmTime: RepeatabilityMetricStats = .init(sameSessionWarmPasses.map(\.timeToContentMs))
            let relaunchDiskWarmTime: RepeatabilityMetricStats = .init(relaunchDiskWarmPasses.map(\.timeToContentMs))
            let coldBaselineApiCount: RepeatabilityMetricStats = .init(coldBaselinePasses.map(\.apiRequestCount))
            let sameSessionWarmApiCount: RepeatabilityMetricStats = .init(sameSessionWarmPasses.map(\.apiRequestCount))
            let relaunchDiskWarmApiCount: RepeatabilityMetricStats = .init(relaunchDiskWarmPasses.map(\.apiRequestCount))
            let coldBaselineApiBytes: RepeatabilityMetricStats = .init(coldBaselinePasses.map(\.apiResponseBytes))
            let sameSessionWarmApiBytes: RepeatabilityMetricStats = .init(sameSessionWarmPasses.map(\.apiResponseBytes))
            let relaunchDiskWarmApiBytes: RepeatabilityMetricStats = .init(relaunchDiskWarmPasses.map(\.apiResponseBytes))
            let coldBaselineImageNetworkCount: RepeatabilityMetricStats = .init(coldBaselinePasses.map(\.imageNetworkRequestCount))
            let sameSessionWarmImageNetworkCount: RepeatabilityMetricStats = .init(sameSessionWarmPasses.map(\.imageNetworkRequestCount))
            let relaunchDiskWarmImageNetworkCount: RepeatabilityMetricStats = .init(relaunchDiskWarmPasses.map(\.imageNetworkRequestCount))
            let coldBaselineImageBytes: RepeatabilityMetricStats = .init(coldBaselinePasses.map(\.imageResponseBytes))
            let sameSessionWarmImageBytes: RepeatabilityMetricStats = .init(sameSessionWarmPasses.map(\.imageResponseBytes))
            let relaunchDiskWarmImageBytes: RepeatabilityMetricStats = .init(relaunchDiskWarmPasses.map(\.imageResponseBytes))

            return .init(
                id: descriptor.id,
                name: descriptor.name,
                userFlow: descriptor.userFlow,
                expectedIterationCount: expectedIterationCount,
                successfulIterationCount: flows.count,
                coldBaselineTimeToContentMs: coldBaselineTime,
                sameSessionWarmTimeToContentMs: sameSessionWarmTime,
                relaunchDiskWarmTimeToContentMs: relaunchDiskWarmTime,
                coldBaselineApiRequestCount: coldBaselineApiCount,
                sameSessionWarmApiRequestCount: sameSessionWarmApiCount,
                relaunchDiskWarmApiRequestCount: relaunchDiskWarmApiCount,
                coldBaselineApiResponseBytes: coldBaselineApiBytes,
                sameSessionWarmApiResponseBytes: sameSessionWarmApiBytes,
                relaunchDiskWarmApiResponseBytes: relaunchDiskWarmApiBytes,
                coldBaselineImageNetworkRequestCount: coldBaselineImageNetworkCount,
                sameSessionWarmImageNetworkRequestCount: sameSessionWarmImageNetworkCount,
                relaunchDiskWarmImageNetworkRequestCount: relaunchDiskWarmImageNetworkCount,
                coldBaselineImageResponseBytes: coldBaselineImageBytes,
                sameSessionWarmImageResponseBytes: sameSessionWarmImageBytes,
                relaunchDiskWarmImageResponseBytes: relaunchDiskWarmImageBytes,
                relaunchDiskWarmImageDiskHitCount: .init(relaunchDiskWarmPasses.map { $0.imageSources["disk", default: 0] }),
                sameSessionWarmUiMarkerLatencyMs: .init(sameSessionWarmPasses.map { $0.uiMarkerLatency.latencyMs }),
                relaunchDiskWarmUiMarkerLatencyMs: .init(relaunchDiskWarmPasses.map { $0.uiMarkerLatency.latencyMs }),
                sameSessionWarmMedianTimeToContentReductionPercent: reductionPercent(cold: coldBaselineTime.median, warm: sameSessionWarmTime.median),
                relaunchDiskWarmMedianTimeToContentReductionPercent: reductionPercent(cold: coldBaselineTime.median, warm: relaunchDiskWarmTime.median),
                sameSessionWarmMedianApiRequestReductionPercent: reductionPercent(cold: coldBaselineApiCount.median, warm: sameSessionWarmApiCount.median),
                relaunchDiskWarmMedianApiRequestReductionPercent: reductionPercent(cold: coldBaselineApiCount.median, warm: relaunchDiskWarmApiCount.median),
                sameSessionWarmMedianApiByteReductionPercent: reductionPercent(cold: coldBaselineApiBytes.median, warm: sameSessionWarmApiBytes.median),
                relaunchDiskWarmMedianApiByteReductionPercent: reductionPercent(cold: coldBaselineApiBytes.median, warm: relaunchDiskWarmApiBytes.median),
                sameSessionWarmMedianImageNetworkRequestReductionPercent: reductionPercent(cold: coldBaselineImageNetworkCount.median, warm: sameSessionWarmImageNetworkCount.median),
                relaunchDiskWarmMedianImageNetworkRequestReductionPercent: reductionPercent(cold: coldBaselineImageNetworkCount.median, warm: relaunchDiskWarmImageNetworkCount.median),
                sameSessionWarmMedianImageByteReductionPercent: reductionPercent(cold: coldBaselineImageBytes.median, warm: sameSessionWarmImageBytes.median),
                relaunchDiskWarmMedianImageByteReductionPercent: reductionPercent(cold: coldBaselineImageBytes.median, warm: relaunchDiskWarmImageBytes.median)
            )
        }
    }
}

private struct RepeatabilityMetricStats: Encodable {
    let values: [Int]
    let min: Int
    let max: Int
    let median: Double
    let p50: Double
    let p95: Double

    init(_ values: [Int]) {
        self.values = values
        let sorted: [Int] = values.sorted()
        min = sorted.first ?? 0
        max = sorted.last ?? 0
        median = RepeatabilityMetricStats.percentile(sorted: sorted, percentile: 0.5)
        p50 = median
        p95 = RepeatabilityMetricStats.percentile(sorted: sorted, percentile: 0.95)
    }

    private static func percentile(sorted: [Int], percentile: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let rank: Int = Swift.max(0, Swift.min(sorted.count - 1, Int(ceil(percentile * Double(sorted.count))) - 1))
        return Double(sorted[rank])
    }
}

private struct RepeatabilityTraceEvidence: Encodable {
    let status: String
    let artifactPath: String?
    let summary: String
    let reason: String

    static let hostSideFallback: RepeatabilityTraceEvidence = .init(
        status: "fallback_recorded",
        artifactPath: nil,
        summary: "xctrace는 host-side CLI 보조 측정으로 분리한다.",
        reason: "iOS XCTest 프로세스 내부에서는 xcrun/xctrace를 직접 실행하지 않는다. Repeatability primary evaluator JSON에 fallback evidence를 남기고, 필요 시 호스트에서 별도 trace artifact를 붙인다."
    )
}

private struct ScreenMarkerLatency: Encodable {
    let screen: String
    let appearMarker: String
    let contentReadyMarker: String
    let latencyMs: Int
    let source: String
    let note: String
}

private struct RepeatabilityFlowMeasurement: Encodable {
    let id: String
    let name: String
    let userFlow: String
    let coldBaseline: RepeatabilityPassMeasurement
    let immediateWarmGuard: RepeatabilityPassMeasurement
    let sameSessionWarm: RepeatabilityPassMeasurement
    let relaunchDiskWarm: RepeatabilityPassMeasurement

    var sameSessionWarmTimeToContentReductionPercent: Double { reductionPercent(cold: coldBaseline.pass.timeToContentMs, warm: sameSessionWarm.pass.timeToContentMs) }
    var sameSessionWarmApiRequestReductionPercent: Double { reductionPercent(cold: coldBaseline.pass.apiRequestCount, warm: sameSessionWarm.pass.apiRequestCount) }
    var sameSessionWarmApiByteReductionPercent: Double { reductionPercent(cold: coldBaseline.pass.apiResponseBytes, warm: sameSessionWarm.pass.apiResponseBytes) }
    var sameSessionWarmImageNetworkRequestReductionPercent: Double { reductionPercent(cold: coldBaseline.pass.imageNetworkRequestCount, warm: sameSessionWarm.pass.imageNetworkRequestCount) }
    var sameSessionWarmImageByteReductionPercent: Double { reductionPercent(cold: coldBaseline.pass.imageResponseBytes, warm: sameSessionWarm.pass.imageResponseBytes) }
    var relaunchDiskWarmTimeToContentReductionPercent: Double { reductionPercent(cold: coldBaseline.pass.timeToContentMs, warm: relaunchDiskWarm.pass.timeToContentMs) }

    enum CodingKeys: String, CodingKey {
        case id, name, userFlow, coldBaseline, immediateWarmGuard, sameSessionWarm, relaunchDiskWarm
        case sameSessionWarmTimeToContentReductionPercent, sameSessionWarmApiRequestReductionPercent, sameSessionWarmApiByteReductionPercent, sameSessionWarmImageNetworkRequestReductionPercent, sameSessionWarmImageByteReductionPercent, relaunchDiskWarmTimeToContentReductionPercent
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(userFlow, forKey: .userFlow)
        try container.encode(coldBaseline, forKey: .coldBaseline)
        try container.encode(immediateWarmGuard, forKey: .immediateWarmGuard)
        try container.encode(sameSessionWarm, forKey: .sameSessionWarm)
        try container.encode(relaunchDiskWarm, forKey: .relaunchDiskWarm)
        try container.encode(sameSessionWarmTimeToContentReductionPercent, forKey: .sameSessionWarmTimeToContentReductionPercent)
        try container.encode(sameSessionWarmApiRequestReductionPercent, forKey: .sameSessionWarmApiRequestReductionPercent)
        try container.encode(sameSessionWarmApiByteReductionPercent, forKey: .sameSessionWarmApiByteReductionPercent)
        try container.encode(sameSessionWarmImageNetworkRequestReductionPercent, forKey: .sameSessionWarmImageNetworkRequestReductionPercent)
        try container.encode(sameSessionWarmImageByteReductionPercent, forKey: .sameSessionWarmImageByteReductionPercent)
        try container.encode(relaunchDiskWarmTimeToContentReductionPercent, forKey: .relaunchDiskWarmTimeToContentReductionPercent)
    }
}

private struct RepeatabilityPassMeasurement: Encodable {
    let id: String
    let name: String
    let pass: RepeatabilityFlowPass
    let serverSummary: RepeatabilityServerSummary
    let resourceVersions: [String: RepeatabilityResourceVersion]
    let resourceFailures: [String: String]
    let serverRequestSample: [RepeatabilityServerRequest]
}

private struct RepeatabilityPolicyGuardMeasurement: Encodable {
    let id: String
    let scenario: String
    let pass: RepeatabilityPassMeasurement
    let expected: String
    let passed: Bool
}

private struct RepeatabilityFlowPass: Encodable {
    let name: String
    let timeToContentMs: Int
    let uiMarkerLatency: ScreenMarkerLatency
    let apiRequestCount: Int
    let apiFailureCount: Int
    let apiResponseBytes: Int
    let imageRequestCount: Int
    let imageNetworkRequestCount: Int
    let imageResponseBytes: Int
    let repositoryCacheOutcomes: [String: Int]
    let imageSources: [String: Int]
    let imageLatencyMs: [Int]
}

private struct RepeatabilityServerMetricsSnapshot: Decodable {
    let summary: RepeatabilityServerSummary
    let scenario: RepeatabilityServerScenario
    let requests: [RepeatabilityServerRequest]
}

private struct RepeatabilityServerSummary: Codable {
    let requestCount: Int
    let responseBytes: Int
    let imageBytes: Int
    let p50DurationMs: Double?
    let p95DurationMs: Double?
}

private struct RepeatabilityServerScenario: Codable {
    let resources: [String: RepeatabilityResourceVersion]
    let resourceFailures: [String: String]
}

private struct RepeatabilityResourceVersion: Codable {
    let version: Int
    let updatedAt: String
}

private struct RepeatabilityServerRequest: Codable {
    let method: String?
    let route: String?
    let resource: String?
    let statusCode: Int?
    let durationMs: Double?
    let responseBytes: Int?
    let imageBytes: Int?
    let version: Int?
    let sessionId: String?
    let memberType: String?
    let runId: String?
}

private func reductionPercent(cold: Int, warm: Int) -> Double {
    guard cold > 0 else { return 0 }
    return (Double(cold - warm) / Double(cold) * 100).rounded(toPlaces: 1)
}

private func reductionPercent(cold: Double, warm: Double) -> Double {
    guard cold > 0 else { return 0 }
    return ((cold - warm) / cold * 100).rounded(toPlaces: 1)
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let divisor: Double = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}
#endif
