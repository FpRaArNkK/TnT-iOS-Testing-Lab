//
//  RemotePerformanceMeasurementTests.swift
//  PresentationTests
//
//  Created by 박민서 on 3/15/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain
@testable import Presentation

final class RemotePerformanceMeasurementTests: XCTestCase {
    private let sessionId: String = "remote-performance-measurement-session"

    func test_remotePerformanceColdWarmFlows_collectPortfolioMetrics() async throws {
        #if !TNT_REMOTE_PERFORMANCE_MEASUREMENT
        throw XCTSkip("Build with -D TNT_REMOTE_PERFORMANCE_MEASUREMENT to run the remote performance measurement.")
        #else
        let environment: [String: String] = ProcessInfo.processInfo.environment
        let baseURL: URL = try requireRemoteURL(environment: environment, key: "TNT_REMOTE_PERFORMANCE_BASE_URL")
        let trainerId: Int64 = try requireRemoteInt64(environment: environment, key: "TNT_REMOTE_PERFORMANCE_TRAINER_ID")
        let outputURL: URL = URL(fileURLWithPath: environment["TNT_REMOTE_PERFORMANCE_OUTPUT"] ?? "/tmp/tnt-remote-performance-measurement.json")
        let rootDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TnTRemotePerformanceMeasurement")
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: rootDirectory)
        }

        var flows: [RemotePerformanceFlowMeasurement] = []
        flows.append(try await measureTrainerHomeFlow(baseURL: baseURL, rootDirectory: rootDirectory, trainerId: trainerId))
        flows.append(try await measureTraineeDietFlow(baseURL: baseURL, rootDirectory: rootDirectory))
        flows.append(try await measureMyPageProfileFlow(baseURL: baseURL, rootDirectory: rootDirectory))

        let result: RemotePerformanceMeasurementResult = RemotePerformanceMeasurementResult(
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            baseURL: baseURL.absoluteString,
            simulator: ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "unknown",
            scenario: RemotePerformanceScenario.coldWarm,
            flows: flows
        )

        let encoder: JSONEncoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data = try encoder.encode(result)
        try data.write(to: outputURL, options: .atomic)
        print("TNT_REMOTE_PERFORMANCE_MEASUREMENT_OUTPUT \(outputURL.path)")

        XCTAssertFalse(flows.isEmpty)
        XCTAssertTrue(flows.allSatisfy { $0.warm.apiRequestCount == 0 })
        XCTAssertTrue(flows.allSatisfy { $0.warm.apiResponseBytes == 0 })
        XCTAssertTrue(flows.allSatisfy { $0.warm.imageNetworkRequestCount == 0 })
        #endif
    }
}

private extension RemotePerformanceMeasurementTests {
    func measureTrainerHomeFlow(baseURL: URL, rootDirectory: URL, trainerId: Int64) async throws -> RemotePerformanceFlowMeasurement {
        try await resetRemoteScenario(baseURL: baseURL)
        let harness: RemotePerformanceFlowHarness = makeHarness(baseURL: baseURL, rootDirectory: rootDirectory, flowName: "trainer-home")
        let repository: TrainerRepositoryImpl = TrainerRepositoryImpl(
            networkService: harness.networkService,
            cacheStore: TrainerDomainCacheStore(baseDirectory: harness.domainCacheDirectory),
            sessionTokenClient: sessionTokenClient,
            cacheMetricsRecorder: harness.repositoryCacheRecorder.recorder
        )
        let imageURLs: [URL] = try makeImageURLs(baseURL: baseURL, names: ["trainee-1.png", "trainee-2.png"])

        let cold: RemotePerformanceFlowPassMeasurement = try await harness.measurePass(name: "cold") {
            _ = try await repository.getMonthlyLessonList(year: 2026, month: 7)
            _ = try await repository.getDateSessionList(date: "2026-03-24")
            let active: GetActiveTraineesListResEntity = try await repository.getActiveTraineesList()
            let traineeId: Int = try XCTUnwrap(active.trainees.first?.id, "Remote RemotePerformance trainer home scenario must include at least one active trainee.")
            _ = try await repository.getConnectedTraineeInfo(trainerId: trainerId, traineeId: Int64(traineeId))
            for imageURL in imageURLs {
                _ = try await harness.imagePipeline.image(for: imageURL)
            }
        }
        let diskWarm: RemotePerformanceImagePassMeasurement = try await harness.measureDiskWarmImagePass(urls: imageURLs)
        let warm: RemotePerformanceFlowPassMeasurement = try await harness.measurePass(name: "warm") {
            _ = try await repository.getMonthlyLessonList(year: 2026, month: 7)
            _ = try await repository.getDateSessionList(date: "2026-03-24")
            let active: GetActiveTraineesListResEntity = try await repository.getActiveTraineesList()
            let traineeId: Int = try XCTUnwrap(active.trainees.first?.id, "Remote RemotePerformance trainer home scenario must include at least one active trainee.")
            _ = try await repository.getConnectedTraineeInfo(trainerId: trainerId, traineeId: Int64(traineeId))
            for imageURL in imageURLs {
                _ = try await harness.imagePipeline.image(for: imageURL)
            }
        }
        return .init(
            id: "trainer-home",
            name: "Trainer Home repeat entry",
            userFlow: "트레이너가 홈에 재진입해 월간 수업 요약, 당일 수업, 활성 회원, 연결 회원 프로필 이미지를 다시 확인하는 흐름",
            cold: cold,
            warm: warm,
            diskWarmImages: diskWarm
        )
    }

    func measureTraineeDietFlow(baseURL: URL, rootDirectory: URL) async throws -> RemotePerformanceFlowMeasurement {
        try await resetRemoteScenario(baseURL: baseURL)
        let harness: RemotePerformanceFlowHarness = makeHarness(baseURL: baseURL, rootDirectory: rootDirectory, flowName: "trainee-diet")
        let repository: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: harness.networkService,
            cacheStore: TraineeDomainCacheStore(baseDirectory: harness.domainCacheDirectory),
            sessionTokenClient: sessionTokenClient,
            cacheMetricsRecorder: harness.repositoryCacheRecorder.recorder
        )
        var coldDietImageURLs: [URL] = []
        let cold: RemotePerformanceFlowPassMeasurement = try await harness.measurePass(name: "cold") {
            coldDietImageURLs = try await loadTraineeDietImages(
                repository: repository,
                baseURL: baseURL,
                pipeline: harness.imagePipeline
            )
        }
        let diskWarm: RemotePerformanceImagePassMeasurement = try await harness.measureDiskWarmImagePass(
            urls: coldDietImageURLs
        )
        let warm: RemotePerformanceFlowPassMeasurement = try await harness.measurePass(name: "warm") {
            _ = try await loadTraineeDietImages(
                repository: repository,
                baseURL: baseURL,
                pipeline: harness.imagePipeline
            )
        }
        return .init(
            id: "trainee-diet-detail",
            name: "Trainee diet detail repeat entry",
            userFlow: "트레이니가 식단 달력에서 같은 날짜와 식단 상세로 재진입해 기록 이미지까지 다시 보는 흐름",
            cold: cold,
            warm: warm,
            diskWarmImages: diskWarm
        )
    }

    func loadTraineeDietImages(
        repository: TraineeRepositoryImpl,
        baseURL: URL,
        pipeline: RemoteImagePipeline
    ) async throws -> [URL] {
        _ = try await repository.getActiveDateList(
            startDate: "2026-03-01",
            endDate: "2026-03-30"
        )
        let activeDateDetail: TraineeActiveDateDetailEntity = try await repository.getActiveDateDetail(
            date: "2026-03-24"
        )
        let dietId: Int = try XCTUnwrap(
            activeDateDetail.records.first?.id,
            "Remote RemotePerformance trainee diet scenario must include at least one diet record."
        )
        let detail: RecordListItemEntity = try await repository.getDietRecordDetail(dietId: dietId)
        let imageURLs: [URL] = [detail.imageUrl].compactMap { imageURL($0, baseURL: baseURL) }
        for imageURL in imageURLs {
            _ = try await pipeline.image(for: imageURL)
        }
        return imageURLs
    }

    func measureMyPageProfileFlow(baseURL: URL, rootDirectory: URL) async throws -> RemotePerformanceFlowMeasurement {
        try await resetRemoteScenario(baseURL: baseURL)
        let harness: RemotePerformanceFlowHarness = makeHarness(baseURL: baseURL, rootDirectory: rootDirectory, flowName: "my-page-profile")
        let repository: UserRepositoryImpl = UserRepositoryImpl(
            networkService: harness.networkService,
            cacheStore: UserDomainCacheStore(baseDirectory: harness.domainCacheDirectory),
            sessionTokenClient: sessionTokenClient,
            cacheMetricsRecorder: harness.repositoryCacheRecorder.recorder
        )
        let imageURLs: [URL] = try makeImageURLs(baseURL: baseURL, names: ["trainer-1.png"])

        let cold: RemotePerformanceFlowPassMeasurement = try await harness.measurePass(name: "cold") {
            _ = try await repository.getMyPageInfo()
            for imageURL in imageURLs {
                _ = try await harness.imagePipeline.image(for: imageURL)
            }
        }
        let diskWarm: RemotePerformanceImagePassMeasurement = try await harness.measureDiskWarmImagePass(urls: imageURLs)
        let warm: RemotePerformanceFlowPassMeasurement = try await harness.measurePass(name: "warm") {
            _ = try await repository.getMyPageInfo()
            for imageURL in imageURLs {
                _ = try await harness.imagePipeline.image(for: imageURL)
            }
        }
        return .init(
            id: "my-page-profile",
            name: "MyPage profile repeat entry",
            userFlow: "마이페이지에 재진입해 회원 정보와 프로필 이미지를 다시 확인하는 흐름",
            cold: cold,
            warm: warm,
            diskWarmImages: diskWarm
        )
    }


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
        return try XCTUnwrap(Int64(rawValue), "Invalid \(key): \(rawValue)")
    }

    func makeHarness(baseURL: URL, rootDirectory: URL, flowName: String) -> RemotePerformanceFlowHarness {
        let networkRecorder: RemoteNetworkObservationRecorder = RemoteNetworkObservationRecorder()
        let repositoryCacheRecorder: RemotePerformanceRepositoryCacheRecorder = RemotePerformanceRepositoryCacheRecorder()
        let imageMetricsRecorder: RemotePerformanceImageMetricsRecorder = RemotePerformanceImageMetricsRecorder()
        let imageCacheDirectory: URL = rootDirectory.appendingPathComponent("\(flowName)-image", isDirectory: true)
        return RemotePerformanceFlowHarness(
            domainCacheDirectory: rootDirectory.appendingPathComponent("\(flowName)-domain", isDirectory: true),
            imagePipeline: RemoteImagePipeline(
                diskStore: .live(baseDirectory: imageCacheDirectory),
                metricsRecorder: imageMetricsRecorder.recorder
            ),
            diskWarmImageCacheDirectory: imageCacheDirectory,
            networkService: RemotePerformanceNetworkService(
                baseURL: baseURL,
                networkRecorder: networkRecorder
            ),
            networkRecorder: networkRecorder,
            repositoryCacheRecorder: repositoryCacheRecorder,
            imageMetricsRecorder: imageMetricsRecorder
        )
    }

    var sessionTokenClient: SessionTokenClient {
        .init(readSessionId: { self.sessionId })
    }

    func makeImageURLs(baseURL: URL, names: [String]) throws -> [URL] {
        try names.map { name in
            try XCTUnwrap(URL(string: "images/\(name)", relativeTo: baseURL)?.absoluteURL)
        }
    }

    func imageURL(_ value: String?, baseURL: URL) -> URL? {
        guard let value, !value.isEmpty else { return nil }
        if let absoluteURL: URL = URL(string: value), absoluteURL.scheme != nil {
            return absoluteURL
        }
        return URL(string: value, relativeTo: baseURL)?.absoluteURL
    }

    func resetRemoteScenario(baseURL: URL) async throws {
        try await postJSON(
            baseURL.appendingPathComponent("__scenario"),
            body: RemotePerformanceScenario.coldWarmPayload
        )
        try await postJSON(
            baseURL.appendingPathComponent("__metrics/reset"),
            body: [:]
        )
    }

    func postJSON(_ url: URL, body: [String: Any]) async throws {
        var request: URLRequest = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        let (_, response): (Data, URLResponse) = try await URLSession.shared.data(for: request)
        guard let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }
}

private struct RemotePerformanceFlowHarness {
    let domainCacheDirectory: URL
    let imagePipeline: RemoteImagePipeline
    let diskWarmImageCacheDirectory: URL
    let networkService: any NetworkServing
    let networkRecorder: RemoteNetworkObservationRecorder
    let repositoryCacheRecorder: RemotePerformanceRepositoryCacheRecorder
    let imageMetricsRecorder: RemotePerformanceImageMetricsRecorder

    func measurePass(
        name: String,
        operation: () async throws -> Void
    ) async throws -> RemotePerformanceFlowPassMeasurement {
        networkRecorder.reset()
        repositoryCacheRecorder.reset()
        imageMetricsRecorder.reset()

        let startedAt: UInt64 = DispatchTime.now().uptimeNanoseconds
        try await operation()
        let elapsedMs: Int = Int((DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000)

        let networkEvents: [NetworkObservationEvent] = networkRecorder.events()
        let repositoryEvents: [RepositoryCacheMetricEvent] = repositoryCacheRecorder.events()
        let imageEvents: [RemoteImageMetricEvent] = imageMetricsRecorder.events()

        return RemotePerformanceFlowPassMeasurement(
            name: name,
            timeToContentMs: elapsedMs,
            apiRequestCount: networkEvents.successCount,
            apiResponseBytes: networkEvents.responseBytes,
            imageRequestCount: imageEvents.networkSuccessCount + imageEvents.memoryHitCount + imageEvents.diskHitCount,
            imageNetworkRequestCount: imageEvents.networkSuccessCount,
            imageResponseBytes: imageEvents.responseBytes,
            repositoryCacheOutcomes: repositoryEvents.outcomeCounts,
            imageSources: imageEvents.sourceCounts,
            imageLatencyMs: imageEvents.latencyValues
        )
    }

    func measureDiskWarmImagePass(urls: [URL]) async throws -> RemotePerformanceImagePassMeasurement {
        let metricsRecorder: RemotePerformanceImageMetricsRecorder = RemotePerformanceImageMetricsRecorder()
        let pipeline: RemoteImagePipeline = RemoteImagePipeline(
            diskStore: .live(baseDirectory: diskWarmImageCacheDirectory),
            metricsRecorder: metricsRecorder.recorder
        )

        let startedAt: UInt64 = DispatchTime.now().uptimeNanoseconds
        for url in urls {
            _ = try await pipeline.image(for: url)
        }
        let elapsedMs: Int = Int((DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000)
        let events: [RemoteImageMetricEvent] = metricsRecorder.events()
        return RemotePerformanceImagePassMeasurement(
            timeMs: elapsedMs,
            imageCount: urls.count,
            imageSources: events.sourceCounts,
            imageLatencyMs: events.latencyValues,
            imageResponseBytes: events.responseBytes
        )
    }
}


private final class RemotePerformanceNetworkService: NetworkServing {
    private let baseURL: URL
    private let networkRecorder: RemoteNetworkObservationRecorder
    private let session: URLSession
    private let decoder: JSONDecoder

    init(
        baseURL: URL,
        networkRecorder: RemoteNetworkObservationRecorder,
        session: URLSession = .shared,
        decoder: JSONDecoder = JSONDecoder()
    ) {
        self.baseURL = baseURL
        self.networkRecorder = networkRecorder
        self.session = session
        self.decoder = decoder
    }

    func request<T: Decodable>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T {
        var request: URLRequest = URLRequest(url: url(for: target))
        request.httpMethod = target.method.rawValue
        target.headers?.forEach { key, value in
            request.setValue(value, forHTTPHeaderField: key)
        }
        request = try target.task.configureURLRequest(request)

        let attributes: [String: String] = [
            "http.method": target.method.rawValue,
            "url.host": baseURL.host ?? "",
            "url.path_template": pathPrefix(for: target) + TargetPathSanitizer.sanitized(target.path)
        ]
        networkRecorder.record(.init(name: "network.request.start", attributes: attributes))

        let (data, response): (Data, URLResponse) = try await session.data(for: request)
        if let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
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

private enum TargetPathSanitizer {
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

private final class RemoteNetworkObservationRecorder: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private var recordedEvents: [NetworkObservationEvent] = []

    var client: NetworkObservabilityClient {
        .init { [weak self] event in
            self?.record(event)
        }
    }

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

private final class RemotePerformanceRepositoryCacheRecorder: @unchecked Sendable {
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

private final class RemotePerformanceImageMetricsRecorder: @unchecked Sendable {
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
    var successCount: Int {
        filter { $0.name == "network.request.success" }.count
    }

    var responseBytes: Int {
        compactMap { $0.attributes["response.body_bytes"].flatMap(Int.init) }.reduce(0, +)
    }
}

private extension Array where Element == RepositoryCacheMetricEvent {
    var outcomeCounts: [String: Int] {
        reduce(into: [:]) { result, event in
            result[event.outcome, default: 0] += 1
        }
    }
}

private extension Array where Element == RemoteImageMetricEvent {
    var networkSuccessCount: Int {
        filter { $0.name == "image.request.success" }.count
    }

    var memoryHitCount: Int {
        filter { $0.attributes["cache.source"] == "memory" }.count
    }

    var diskHitCount: Int {
        filter { $0.attributes["cache.source"] == "disk" }.count
    }

    var responseBytes: Int {
        compactMap { $0.attributes["response.body_bytes"].flatMap(Int.init) }.reduce(0, +)
    }

    var sourceCounts: [String: Int] {
        reduce(into: [:]) { result, event in
            if let source: String = event.attributes["cache.source"] {
                result[source, default: 0] += 1
            }
        }
    }

    var latencyValues: [Int] {
        compactMap { $0.attributes["duration_ms"].flatMap(Int.init) }
    }
}

private struct RemotePerformanceMeasurementResult: Encodable {
    let generatedAt: String
    let baseURL: String
    let simulator: String
    let scenario: RemotePerformanceScenario
    let flows: [RemotePerformanceFlowMeasurement]
}

private struct RemotePerformanceScenario: Encodable {
    let cacheProfile: String
    let apiColdDelayMs: String
    let apiWarmDelayMs: String
    let imageColdDelayMs: String
    let imageWarmDelayMs: String
    let errorRate: Double
    let failureMode: String

    static let coldWarm: RemotePerformanceScenario = .init(
        cacheProfile: "cold-warm",
        apiColdDelayMs: "160-320",
        apiWarmDelayMs: "60-150",
        imageColdDelayMs: "250-700",
        imageWarmDelayMs: "30-120",
        errorRate: 0,
        failureMode: "none"
    )

    static let coldWarmPayload: [String: Any] = [
        "cacheProfile": "cold-warm",
        "failureMode": "none",
        "memberType": "TRAINER",
        "errorRate": 0,
        "apiColdDelayMinMs": 160,
        "apiColdDelayMaxMs": 320,
        "apiWarmDelayMinMs": 60,
        "apiWarmDelayMaxMs": 150,
        "imageColdDelayMinMs": 250,
        "imageColdDelayMaxMs": 700,
        "imageWarmDelayMinMs": 30,
        "imageWarmDelayMaxMs": 120,
        "imageChunkDelayMs": 0
    ]
}

private struct RemotePerformanceFlowMeasurement: Encodable {
    let id: String
    let name: String
    let userFlow: String
    let cold: RemotePerformanceFlowPassMeasurement
    let warm: RemotePerformanceFlowPassMeasurement
    let diskWarmImages: RemotePerformanceImagePassMeasurement

    var timeToContentReductionPercent: Double {
        guard cold.timeToContentMs > 0 else { return 0 }
        return (Double(cold.timeToContentMs - warm.timeToContentMs) / Double(cold.timeToContentMs) * 100).rounded(toPlaces: 1)
    }

    var apiRequestReductionPercent: Double {
        reductionPercent(cold: cold.apiRequestCount, warm: warm.apiRequestCount)
    }

    var apiByteReductionPercent: Double {
        reductionPercent(cold: cold.apiResponseBytes, warm: warm.apiResponseBytes)
    }

    var imageNetworkRequestReductionPercent: Double {
        reductionPercent(cold: cold.imageNetworkRequestCount, warm: warm.imageNetworkRequestCount)
    }

    var imageByteReductionPercent: Double {
        reductionPercent(cold: cold.imageResponseBytes, warm: warm.imageResponseBytes)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case userFlow
        case cold
        case warm
        case diskWarmImages
        case timeToContentReductionPercent
        case apiRequestReductionPercent
        case apiByteReductionPercent
        case imageNetworkRequestReductionPercent
        case imageByteReductionPercent
    }

    func encode(to encoder: Encoder) throws {
        var container: KeyedEncodingContainer<CodingKeys> = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(userFlow, forKey: .userFlow)
        try container.encode(cold, forKey: .cold)
        try container.encode(warm, forKey: .warm)
        try container.encode(diskWarmImages, forKey: .diskWarmImages)
        try container.encode(timeToContentReductionPercent, forKey: .timeToContentReductionPercent)
        try container.encode(apiRequestReductionPercent, forKey: .apiRequestReductionPercent)
        try container.encode(apiByteReductionPercent, forKey: .apiByteReductionPercent)
        try container.encode(imageNetworkRequestReductionPercent, forKey: .imageNetworkRequestReductionPercent)
        try container.encode(imageByteReductionPercent, forKey: .imageByteReductionPercent)
    }
}

private struct RemotePerformanceFlowPassMeasurement: Encodable {
    let name: String
    let timeToContentMs: Int
    let apiRequestCount: Int
    let apiResponseBytes: Int
    let imageRequestCount: Int
    let imageNetworkRequestCount: Int
    let imageResponseBytes: Int
    let repositoryCacheOutcomes: [String: Int]
    let imageSources: [String: Int]
    let imageLatencyMs: [Int]
}

private struct RemotePerformanceImagePassMeasurement: Encodable {
    let timeMs: Int
    let imageCount: Int
    let imageSources: [String: Int]
    let imageLatencyMs: [Int]
    let imageResponseBytes: Int
}

private func reductionPercent(cold: Int, warm: Int) -> Double {
    guard cold > 0 else { return 0 }
    return (Double(cold - warm) / Double(cold) * 100).rounded(toPlaces: 1)
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let divisor: Double = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}
