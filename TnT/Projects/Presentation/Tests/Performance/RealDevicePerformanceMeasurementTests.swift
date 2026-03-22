//
//  RealDevicePerformanceMeasurementTests.swift
//  PresentationTests
//
//  Created by 박민서 on 3/22/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import Domain
import XCTest
@testable import Presentation

// swiftlint:disable file_length
final class RealDevicePerformanceMeasurementTests: XCTestCase {
    func test_realDeviceMeasurementScreenMetricTimestamp_preservesMillisecondPrecision() {
        let timestamp: Date = Date(timeIntervalSince1970: 1_000.123)

        XCTAssertEqual(
            PerformanceMetricTimestamp.millisecondsSince1970(timestamp),
            1_000_123
        )
    }

    func test_realDeviceMeasurementDeviceStateSnapshot_mapsThermalStatesToArtifactContract() {
        XCTAssertEqual(PerformanceDeviceStateSnapshot.thermalStateName(.nominal), "nominal")
        XCTAssertEqual(PerformanceDeviceStateSnapshot.thermalStateName(.fair), "fair")
        XCTAssertEqual(PerformanceDeviceStateSnapshot.thermalStateName(.serious), "serious")
        XCTAssertEqual(PerformanceDeviceStateSnapshot.thermalStateName(.critical), "critical")
    }

    func test_realDeviceMeasurementDeviceStateSnapshot_normalizesBatteryLevelToPercent() {
        XCTAssertNil(PerformanceDeviceStateSnapshot.batteryPercent(level: -1))
        XCTAssertNil(PerformanceDeviceStateSnapshot.batteryPercent(level: 1.01))
        XCTAssertEqual(PerformanceDeviceStateSnapshot.batteryPercent(level: 0), 0)
        XCTAssertEqual(PerformanceDeviceStateSnapshot.batteryPercent(level: 0.876), 88)
        XCTAssertEqual(PerformanceDeviceStateSnapshot.batteryPercent(level: 1), 100)
    }

    #if !TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    func test_realDeviceMeasurementSessionBootstrap_preservesDefaultOnboardingWithoutMeasurementBuild() {
        XCTAssertEqual(
            MeasurementSessionBootstrapPolicy.plan(
                hasStoredSession: false,
                environment: completeMeasurementEnvironment
            ),
            SessionBootstrapPolicy.plan(hasStoredSession: false)
        )
    }
    #else
    func test_realDeviceMeasurementSessionBootstrap_requiresSessionCheckForCompleteMeasurementLaunch() {
        XCTAssertEqual(
            MeasurementSessionBootstrapPolicy.plan(
                hasStoredSession: false,
                environment: completeMeasurementEnvironment
            ),
            .requiresSessionCheck
        )
    }

    func test_realDeviceMeasurementSessionBootstrap_preservesDefaultOnboardingForPartialMeasurementLaunch() {
        var partialEnvironment: [String: String] = completeMeasurementEnvironment
        partialEnvironment.removeValue(forKey: "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID")

        XCTAssertEqual(
            MeasurementSessionBootstrapPolicy.plan(
                hasStoredSession: false,
                environment: partialEnvironment
            ),
            SessionBootstrapPolicy.plan(hasStoredSession: false)
        )
    }
    #endif

    // swiftlint:disable:next function_body_length
    func test_realDeviceMeasurementSimulatorReadiness_recordsServerIdentityLifecycleAndCorrelation() async throws {
        #if !TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
        throw XCTSkip("Build with -D TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT to run real-device performance readiness.")
        #else
        let environment: [String: String] = ProcessInfo.processInfo.environment
        let baseURL: URL = try requireURL(environment, key: "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL")
        let expectedBuildSHA: String = try requireValue(environment, key: "TNT_PERFORMANCE_MEASUREMENT_EXPECTED_SERVER_BUILD_SHA")
        let baselineCodeRevision: String = try requireValue(environment, key: "TNT_PERFORMANCE_MEASUREMENT_BASELINE_CODE_REVISION")
        let outputURL: URL = URL(
            fileURLWithPath: environment["TNT_PERFORMANCE_MEASUREMENT_OUTPUT"] ?? "/tmp/tnt-performance-measurement-simulator-readiness.json"
        )
        let runId: String = environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"] ?? "performance-measurement-readiness-\(UUID().uuidString)"
        let seed: String = environment["TNT_PERFORMANCE_MEASUREMENT_SEED"] ?? "performance-measurement-readiness-seed"
        let client: MeasurementServerClient = MeasurementServerClient(baseURL: baseURL)

        let healthResponse: RealDeviceMeasurementHTTPResponse<RealDeviceMeasurementServerHealth> = try await client.get(path: "__health")
        let health: RealDeviceMeasurementServerHealth = healthResponse.body
        XCTAssertTrue(health.isHealthy)
        XCTAssertEqual(health.service, "tnt-caching-fixture-server")
        XCTAssertEqual(health.buildSha, expectedBuildSHA)
        XCTAssertEqual(health.fixtureVersion, "natural-measurement-v1")
        XCTAssertEqual(health.metricsSchemaVersion, 2)
        XCTAssertFalse(try healthResponse.requireRequestId().isEmpty)

        try await performWithBestEffortRunCleanup(client: client, runId: runId) {
            let createResponse: RealDeviceMeasurementHTTPResponse<RealDeviceMeasurementCreateRunResponse> = try await client.post(
                path: "__scenario",
                body: [
                    "runId": runId,
                    "profile": "realistic-repeat",
                    "seed": seed,
                    "setActive": false
                ]
            )
            let createdScenario: RealDeviceMeasurementScenarioSnapshot = createResponse.body.scenario
            XCTAssertEqual(createdScenario.runId, runId)
            XCTAssertEqual(createdScenario.seed, seed)
            XCTAssertEqual(createdScenario.phase, "cold")
            XCTAssertEqual(createdScenario.scenarioTimeMs, 0)
            XCTAssertTrue(createdScenario.manifestId.hasPrefix("sha256:"))

            let resetResponse: RealDeviceMeasurementHTTPResponse<MetricsResetResponse> = try await client.post(
                path: "__metrics/reset",
                body: ["runId": runId]
            )
            XCTAssertEqual(resetResponse.body.metrics.runId, runId)
            XCTAssertEqual(resetResponse.body.metrics.manifestId, createdScenario.manifestId)
            XCTAssertEqual(resetResponse.body.metrics.summary.requestCount, 0)

            let memberResponse: RealDeviceMeasurementHTTPResponse<RealDeviceMeasurementMemberResponse> = try await client.get(
                path: "members",
                queryItems: [URLQueryItem(name: "runId", value: runId)]
            )
            let responseRequestId: String = try memberResponse.requireRequestId()
            XCTAssertFalse(memberResponse.data.isEmpty)

            let metricsResponse: RealDeviceMeasurementHTTPResponse<RealDeviceMeasurementMetricsSnapshot> = try await client.get(
                path: "__metrics",
                queryItems: [URLQueryItem(name: "runId", value: runId)]
            )
            let metrics: RealDeviceMeasurementMetricsSnapshot = metricsResponse.body
            XCTAssertEqual(metrics.metricsSchemaVersion, 2)
            XCTAssertEqual(metrics.buildSha, expectedBuildSHA)
            XCTAssertEqual(metrics.fixtureVersion, "natural-measurement-v1")
            XCTAssertEqual(metrics.runId, runId)
            XCTAssertEqual(metrics.manifestId, createdScenario.manifestId)

            let correlatedRequest: RealDeviceMeasurementServerRequest = try XCTUnwrap(
                metrics.requests.first { $0.requestId == responseRequestId },
                "The response X-Fixture-Request-Id must exist in the server metrics request log."
            )
            XCTAssertEqual(correlatedRequest.route, "GET /members")
            XCTAssertEqual(correlatedRequest.runId, runId)
            XCTAssertEqual(correlatedRequest.statusCode, 200)
            XCTAssertEqual(correlatedRequest.terminationReason, "finish")
            XCTAssertFalse(correlatedRequest.aborted)
            XCTAssertGreaterThan(correlatedRequest.responseBytes, 0)
            XCTAssertGreaterThan(correlatedRequest.actualBodyBytesWritten, 0)

            let advanceResponse: RealDeviceMeasurementHTTPResponse<ClockUpdateResponse> = try await client.post(
                path: "__scenario/clock/advance",
                body: ["runId": runId, "byMs": 90_000]
            )
            XCTAssertEqual(advanceResponse.body.scenarioTimeMs, 90_000)
            XCTAssertEqual(advanceResponse.body.phase, "revisit")
            XCTAssertEqual(advanceResponse.body.appliedEvents.count, 1)

            let deleteResponse: RealDeviceMeasurementHTTPResponse<RealDeviceMeasurementDeleteRunResponse> = try await client.delete(
                path: "__scenario",
                queryItems: [URLQueryItem(name: "runId", value: runId)]
            )
            XCTAssertTrue(deleteResponse.body.wasDeleted)
            XCTAssertEqual(deleteResponse.body.runId, runId)

            let deletedLookup: RealDeviceMeasurementRawHTTPResponse = try await client.getRaw(
                path: "__scenario",
                queryItems: [URLQueryItem(name: "runId", value: runId)],
                acceptedStatusCodes: [404]
            )
            XCTAssertEqual(deletedLookup.statusCode, 404)

            let artifact: ReadinessArtifact = .init(
                evidenceClass: "simulator-dry-run",
                physicalDevicePerformanceClaim: false,
                cacheToPixelClaim: false,
                generatedAt: ISO8601DateFormatter().string(from: Date()),
                simulator: environment["SIMULATOR_DEVICE_NAME"] ?? "unknown",
                appCommit: environment["TNT_PERFORMANCE_MEASUREMENT_APP_COMMIT"] ?? "unknown",
                revisionGate: .init(
                    baselineCodeRevision: baselineCodeRevision,
                    frozen: true,
                    measurementOnlyAllowlist: [
                        "TnT/Projects/Data/Sources/Network/Foundation/NetworkObservabilityClient.swift",
                        "TnT/Projects/Data/Sources/Network/NetworkService.swift",
                        "TnT/Projects/Data/Sources/Network/Service/Config/Config.swift",
                        "TnT/Projects/Data/Tests/Network/Service/NetworkServicePolicyTests.swift",
                        "TnT/Projects/Presentation/Sources/Coordinator/AppFlow/AppFlowCoordinatorFeature.swift",
                        "TnT/Projects/Presentation/Sources/Performance/ScreenPerformanceMetricsRecorder.swift",
                        "TnT/Projects/Presentation/Tests/Performance/RealDevicePerformanceMeasurementTests.swift",
                        "TnT/Tuist/Config/Info.plist",
                        "scripts/run_real_device_performance_measurement.sh",
                        "scripts/validate_performance_measurement_artifacts.sh",
                        "scripts/fixtures/performance-measurement"
                    ]
                ),
                server: health,
                serverExpectation: .init(
                    buildSha: expectedBuildSHA,
                    fixtureVersion: "natural-measurement-v1",
                    metricsSchemaVersion: 2
                ),
                measurementContract: .contentReady,
                run: .init(
                    runId: runId,
                    seed: seed,
                    manifestId: createdScenario.manifestId,
                    initialScenarioState: createdScenario.phase,
                    revisitedScenarioState: advanceResponse.body.phase,
                    scenarioTimeMs: advanceResponse.body.scenarioTimeMs,
                    deleted: deletedLookup.statusCode == 404
                ),
                correlation: .init(
                    responseRequestId: responseRequestId,
                    metricsRequestId: correlatedRequest.requestId,
                    route: correlatedRequest.route,
                    statusCode: correlatedRequest.statusCode,
                    terminationReason: correlatedRequest.terminationReason,
                    serverResponseBytes: correlatedRequest.responseBytes,
                    serverActualBodyBytesWritten: correlatedRequest.actualBodyBytesWritten,
                    clientReceivedBodyBytes: memberResponse.data.count
                )
            )
            try FileManager.default.createDirectory(
                at: outputURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder: JSONEncoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let artifactData: Data = try encoder.encode(artifact)
            try artifactData.write(to: outputURL, options: .atomic)
            print("TNT_PERFORMANCE_MEASUREMENT_SIMULATOR_READINESS_OUTPUT \(outputURL.path)")
            print("TNT_PERFORMANCE_MEASUREMENT_SIMULATOR_READINESS_BASE64 \(artifactData.base64EncodedString())")
        }
        #endif
    }

    #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    func test_realDeviceMeasurementRunCleanup_deletesRunAfterCreateResponseDecodeFailure() async throws {
        MeasurementCleanupURLProtocol.reset()
        let configuration: URLSessionConfiguration = .ephemeral
        configuration.protocolClasses = [MeasurementCleanupURLProtocol.self]
        let session: URLSession = URLSession(configuration: configuration)
        let client: MeasurementServerClient = MeasurementServerClient(
            baseURL: try XCTUnwrap(URL(string: "https://cleanup.test")),
            session: session
        )
        let runId: String = "performance-measurement-cleanup-decode-failure"

        do {
            try await performWithBestEffortRunCleanup(client: client, runId: runId) {
                let _: RealDeviceMeasurementHTTPResponse<RealDeviceMeasurementCreateRunResponse> = try await client.post(
                    path: "__scenario",
                    body: ["runId": runId]
                )
            }
            XCTFail("Malformed create response must fail decoding.")
        } catch is DecodingError {
            XCTAssertEqual(MeasurementCleanupURLProtocol.requests(), [
                "POST /__scenario",
                "DELETE /__scenario?runId=performance-measurement-cleanup-decode-failure"
            ])
        }
    }
    #endif
}

private extension RealDevicePerformanceMeasurementTests {
    var completeMeasurementEnvironment: [String: String] {
        [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "https://measurement.example.invalid",
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "performance-measurement-session-bootstrap",
            "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "performance-measurement-screening",
            "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "trainer-home",
            "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "screening-01"
        ]
    }
}

#if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
private extension RealDevicePerformanceMeasurementTests {
    func performWithBestEffortRunCleanup(
        client: MeasurementServerClient,
        runId: String,
        operation: () async throws -> Void
    ) async throws {
        do {
            try await operation()
        } catch {
            try? await client.deleteRun(runId: runId)
            throw error
        }
    }

    func requireValue(_ environment: [String: String], key: String) throws -> String {
        guard let value: String = environment[key], !value.isEmpty else {
            throw XCTSkip("Set \(key) to run real-device performance readiness.")
        }
        return value
    }

    func requireURL(_ environment: [String: String], key: String) throws -> URL {
        let value: String = try requireValue(environment, key: key)
        return try XCTUnwrap(URL(string: value), "Invalid \(key): \(value)")
    }
}

private final class MeasurementCleanupURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock: NSLock = NSLock()
    private static var recordedRequests: [String] = []

    static func reset() {
        lock.withLock {
            recordedRequests = []
        }
    }

    static func requests() -> [String] {
        lock.withLock { recordedRequests }
    }

    // swiftlint:disable:next static_over_final_class
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "cleanup.test"
    }

    // swiftlint:disable:next static_over_final_class
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url: URL = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let method: String = request.httpMethod ?? "GET"
        let query: String = url.query.map { "?\($0)" } ?? ""
        Self.lock.withLock {
            Self.recordedRequests.append("\(method) \(url.path)\(query)")
        }

        let data: Data
        if method == "POST" {
            data = Data("{".utf8)
        } else {
            data = Data(#"{"ok":true,"runId":"performance-measurement-cleanup-decode-failure"}"#.utf8)
        }
        let response: HTTPURLResponse = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class MeasurementServerClient: @unchecked Sendable {
    private let baseURL: URL
    private let session: URLSession
    private let decoder: JSONDecoder

    init(baseURL: URL, session: URLSession = .shared, decoder: JSONDecoder = JSONDecoder()) {
        self.baseURL = baseURL
        self.session = session
        self.decoder = decoder
    }

    func get<T: Decodable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:]
    ) async throws -> RealDeviceMeasurementHTTPResponse<T> {
        try await request(path: path, method: "GET", queryItems: queryItems, headers: headers)
    }

    func post<T: Decodable>(path: String, body: [String: Any]) async throws -> RealDeviceMeasurementHTTPResponse<T> {
        try await request(path: path, method: "POST", body: body)
    }

    func delete<T: Decodable>(path: String, queryItems: [URLQueryItem]) async throws -> RealDeviceMeasurementHTTPResponse<T> {
        try await request(path: path, method: "DELETE", queryItems: queryItems)
    }

    func getRaw(
        path: String,
        queryItems: [URLQueryItem],
        acceptedStatusCodes: Set<Int>
    ) async throws -> RealDeviceMeasurementRawHTTPResponse {
        let url: URL = try makeURL(path: path, queryItems: queryItems)
        let (data, response): (Data, URLResponse) = try await session.data(from: url)
        let httpResponse: HTTPURLResponse = try XCTUnwrap(response as? HTTPURLResponse)
        guard acceptedStatusCodes.contains(httpResponse.statusCode) else {
            throw RealDeviceMeasurementHTTPError.unexpectedStatus(httpResponse.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return .init(statusCode: httpResponse.statusCode, data: data)
    }

    func deleteRun(runId: String) async throws {
        let _: RealDeviceMeasurementHTTPResponse<RealDeviceMeasurementDeleteRunResponse> = try await delete(
            path: "__scenario",
            queryItems: [URLQueryItem(name: "runId", value: runId)]
        )
    }

    private func request<T: Decodable>(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: [String: Any]? = nil
    ) async throws -> RealDeviceMeasurementHTTPResponse<T> {
        var request: URLRequest = URLRequest(url: try makeURL(path: path, queryItems: queryItems))
        request.httpMethod = method
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response): (Data, URLResponse) = try await session.data(for: request)
        let httpResponse: HTTPURLResponse = try XCTUnwrap(response as? HTTPURLResponse)
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw RealDeviceMeasurementHTTPError.unexpectedStatus(httpResponse.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return .init(body: try decoder.decode(T.self, from: data), data: data, response: httpResponse)
    }

    private func makeURL(path: String, queryItems: [URLQueryItem]) throws -> URL {
        let pathURL: URL = baseURL.appendingPathComponent(path)
        guard !queryItems.isEmpty else { return pathURL }
        var components: URLComponents = try XCTUnwrap(URLComponents(url: pathURL, resolvingAgainstBaseURL: false))
        components.queryItems = queryItems
        return try XCTUnwrap(components.url)
    }
}

private struct RealDeviceMeasurementHTTPResponse<Body> {
    let body: Body
    let data: Data
    let response: HTTPURLResponse

    func requireRequestId() throws -> String {
        try XCTUnwrap(response.value(forHTTPHeaderField: "X-Fixture-Request-Id"))
    }
}

private struct RealDeviceMeasurementRawHTTPResponse {
    let statusCode: Int
    let data: Data
}

private enum RealDeviceMeasurementHTTPError: Error {
    case unexpectedStatus(Int, String)
}

private struct RealDeviceMeasurementServerHealth: Codable {
    let isHealthy: Bool
    let service: String
    let buildSha: String
    let buildTime: String
    let fixtureVersion: String
    let metricsSchemaVersion: Int

    enum CodingKeys: String, CodingKey {
        case isHealthy = "ok"
        case service, buildSha, buildTime, fixtureVersion, metricsSchemaVersion
    }
}

private struct RealDeviceMeasurementCreateRunResponse: Decodable {
    let scenario: RealDeviceMeasurementScenarioSnapshot
}
private struct RealDeviceMeasurementScenarioSnapshot: Decodable {
    let runId: String
    let seed: String
    let manifestId: String
    let scenarioTimeMs: Int
    let phase: String
}
private struct MetricsResetResponse: Decodable {
    let metrics: RealDeviceMeasurementMetricsSnapshot
}
private struct RealDeviceMeasurementMetricsSnapshot: Decodable {
    let metricsSchemaVersion: Int
    let buildSha: String
    let fixtureVersion: String
    let runId: String
    let manifestId: String
    let summary: RealDeviceMeasurementMetricsSummary
    let requests: [RealDeviceMeasurementServerRequest]
}
private struct RealDeviceMeasurementMetricsSummary: Codable {
    let requestCount: Int
    let responseBytes: Int
    let actualBodyBytesWritten: Int
}
private struct RealDeviceMeasurementServerRequest: Codable {
    let requestId: String
    let route: String
    let runId: String
    let statusCode: Int
    let responseBytes: Int
    let actualBodyBytesWritten: Int
    let aborted: Bool
    let terminationReason: String
}
private struct ClockUpdateResponse: Decodable {
    let scenarioTimeMs: Int
    let phase: String
    let appliedEvents: [RealDeviceMeasurementAppliedEvent]
}
private struct RealDeviceMeasurementAppliedEvent: Decodable {
    let type: String
}
private struct RealDeviceMeasurementDeleteRunResponse: Decodable {
    let wasDeleted: Bool
    let runId: String

    enum CodingKeys: String, CodingKey {
        case wasDeleted = "ok"
        case runId
    }
}
private struct RealDeviceMeasurementMemberResponse: Decodable {
    let id: Int64?
}
private struct ReadinessArtifact: Encodable {
    let evidenceClass: String
    let physicalDevicePerformanceClaim: Bool
    let cacheToPixelClaim: Bool
    let generatedAt: String
    let simulator: String
    let appCommit: String
    let revisionGate: RealDeviceMeasurementRevisionGate
    let server: RealDeviceMeasurementServerHealth
    let serverExpectation: RealDeviceMeasurementServerExpectation
    let measurementContract: PerformanceMeasurementContract
    let run: RealDeviceMeasurementRunEvidence
    let correlation: RealDeviceMeasurementCorrelationEvidence
}
private struct RealDeviceMeasurementServerExpectation: Encodable {
    let buildSha: String
    let fixtureVersion: String
    let metricsSchemaVersion: Int
}
private struct PerformanceMeasurementContract: Encodable {
    let id: String
    let schemaVersion: Int
    let beginEvent: PerformanceMeasurementEventContract
    let endEvent: PerformanceMeasurementEventContract
    let markerMetricName: String
    let presentationEvidence: PresentationEvidenceContract
    let failurePolicy: PerformanceMeasurementFailurePolicy

    static let contentReady: PerformanceMeasurementContract = .init(
        id: "performance-measurement-contract-v1",
        schemaVersion: 1,
        beginEvent: .init(
            name: "appear",
            ownerLayer: "presentation-reducer",
            meaning: "reducer-received-screen-appear"
        ),
        endEvent: .init(
            name: "content_ready",
            ownerLayer: "presentation-reducer",
            meaning: "reducer-applied-content-state"
        ),
        markerMetricName: "contentReadyMarkerMs",
        presentationEvidence: .init(
            eventName: "view_presented",
            ownerLayer: "view-ui-layer",
            status: "not-captured",
            requiredForCacheToPixelClaim: true
        ),
        failurePolicy: .init(
            missing: "iteration-fail",
            duplicate: "iteration-fail",
            outOfOrder: "iteration-fail",
            zeroSubstitution: false
        )
    )
}
private struct PerformanceMeasurementEventContract: Encodable {
    let name: String
    let ownerLayer: String
    let meaning: String
}
private struct PresentationEvidenceContract: Encodable {
    let eventName: String
    let ownerLayer: String
    let status: String
    let requiredForCacheToPixelClaim: Bool
}
private struct PerformanceMeasurementFailurePolicy: Encodable {
    let missing: String
    let duplicate: String
    let outOfOrder: String
    let zeroSubstitution: Bool
}
private struct RealDeviceMeasurementRevisionGate: Encodable {
    let baselineCodeRevision: String
    let frozen: Bool
    let measurementOnlyAllowlist: [String]
}
private struct RealDeviceMeasurementRunEvidence: Encodable {
    let runId: String
    let seed: String
    let manifestId: String
    let initialScenarioState: String
    let revisitedScenarioState: String
    let scenarioTimeMs: Int
    let deleted: Bool
}

private struct RealDeviceMeasurementCorrelationEvidence: Encodable {
    let responseRequestId: String
    let metricsRequestId: String
    let route: String
    let statusCode: Int
    let terminationReason: String
    let serverResponseBytes: Int
    let serverActualBodyBytesWritten: Int
    let clientReceivedBodyBytes: Int
}
#endif
// swiftlint:enable file_length
