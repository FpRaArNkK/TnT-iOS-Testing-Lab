//
//  UserRepositoryCacheTests.swift
//  DataTests
//
//  Created by 박민서 on 3/10/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain

final class UserRepositoryCacheTests: XCTestCase {
    #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    func test_screenMeasurementBypass_readsNetworkEveryTimeAndKeepsWritingSnapshot() async throws {
        let measuredPhaseKey: String = "TNT_SCREEN_CACHE_PERFORMANCE_MEASURED_PHASE_ACTIVE"
        UserDefaults.standard.set(true, forKey: measuredPhaseKey)
        defer { UserDefaults.standard.removeObject(forKey: measuredPhaseKey) }

        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(
            myPageInfoResultData: makeMyPageResponseData(name: "network")
        )
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let environment: [String: String] = [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "http://fixture.example:3002",
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run-1",
            "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "cohort-1",
            "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "my-page-reentry",
            "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "my-page-reentry-01",
            "TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE": "screen-cache-measurement",
            "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT": "cache-bypass"
        ]
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { nil }),
            cacheMetricsRecorder: metricsRecorder.recorder,
            cachePolicyEnvironment: { environment }
        )

        _ = try await sut.getMyPageInfo()
        _ = try await sut.getMyPageInfo()

        XCTAssertEqual(networkService.requestedPaths, ["/members", "/members"])
        XCTAssertEqual(metricsRecorder.events().filter { $0.outcome == "bypass" }.count, 2)
        let savedNamespace: String? = await cacheStore.lastNamespace()
        let savedMyPageInfo: UserMyPageEntity? = await cacheStore.savedMyPageInfo()
        XCTAssertEqual(savedNamespace, "screen-cache-measurement")
        XCTAssertEqual(savedMyPageInfo?.name, "network")
    }
    #endif

    func test_myPageProfileWarmFlow_recordsCacheEvidence() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService()
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        _ = try await sut.getMyPageInfo()
        let coldRequestCount: Int = networkService.requestedPaths.count

        _ = try await sut.getMyPageInfo()
        let warmRequestCount: Int = networkService.requestedPaths.count - coldRequestCount

        let events: [RepositoryCacheMetricEvent] = metricsRecorder.events()
        XCTAssertEqual(coldRequestCount, 1)
        XCTAssertEqual(warmRequestCount, 0)
        XCTAssertEqual(events.filter { $0.outcome == "fresh_miss" }.count, 1)
        XCTAssertEqual(events.filter { $0.outcome == "network_refresh" }.count, 1)
        XCTAssertEqual(events.filter { $0.outcome == "fresh_hit" }.count, 1)
    }

    func test_getMyPageInfo_returnsFreshCacheWithoutNetworkRequest() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "cached"))
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService()
        let sut: UserRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: UserMyPageEntity = try await sut.getMyPageInfo()
        let lastNamespace: String? = await cacheStore.lastNamespace()

        XCTAssertEqual(result.name, "cached")
        XCTAssertEqual(networkService.requestedPaths, [])
        XCTAssertEqual(lastNamespace, "session-A")
    }

    func test_getMyPageInfo_recordsCacheHitMetric() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "cached"))
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService()
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        _ = try await sut.getMyPageInfo()

        XCTAssertEqual(metricsRecorder.events(), [
            .init(
                repository: "UserRepository",
                cacheKey: "user.my_page_info",
                outcome: "fresh_hit"
            )
        ])
    }

    func test_getMyPageInfo_recordsCacheMissAndRefreshMetrics() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(
            myPageInfoResultData: makeMyPageResponseData(name: "network")
        )
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        _ = try await sut.getMyPageInfo()

        XCTAssertEqual(metricsRecorder.events(), [
            .init(
                repository: "UserRepository",
                cacheKey: "user.my_page_info",
                outcome: "fresh_miss"
            ),
            .init(
                repository: "UserRepository",
                cacheKey: "user.my_page_info",
                outcome: "network_refresh"
            )
        ])
    }

    func test_getMyPageInfo_recordsStaleFallbackMetric() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "stale"), age: 60 * 10)
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(error: NetworkError.timeout)
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        _ = try await sut.getMyPageInfo()

        XCTAssertEqual(metricsRecorder.events(), [
            .init(
                repository: "UserRepository",
                cacheKey: "user.my_page_info",
                outcome: "fresh_miss"
            ),
            .init(
                repository: "UserRepository",
                cacheKey: "user.my_page_info",
                outcome: "stale_fallback"
            )
        ])
    }

    func test_getMyPageInfo_savesNetworkResultWhenFreshCacheMisses() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(
            myPageInfoResultData: makeMyPageResponseData(name: "network")
        )
        let sut: UserRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: UserMyPageEntity = try await sut.getMyPageInfo()
        let savedMyPageInfo: UserMyPageEntity? = await cacheStore.savedMyPageInfo()

        XCTAssertEqual(result.name, "network")
        XCTAssertEqual(networkService.requestedPaths, ["/members"])
        XCTAssertEqual(savedMyPageInfo?.name, "network")
    }

    func test_getMyPageInfo_refreshesNetworkWhenSnapshotIsPastFreshTTL() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "expired-fresh"), age: (60 * 5) + 1)
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(
            myPageInfoResultData: makeMyPageResponseData(name: "network")
        )
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        let result: UserMyPageEntity = try await sut.getMyPageInfo()
        let myPageMaxAgeCalls: [TimeInterval?] = await cacheStore.myPageMaxAgeCalls()
        let events: [RepositoryCacheMetricEvent] = metricsRecorder.events()

        XCTAssertEqual(result.name, "network")
        XCTAssertEqual(networkService.requestedPaths, ["/members"])
        XCTAssertEqual(myPageMaxAgeCalls, [60 * 5])
        XCTAssertEqual(events.map(\.outcome), ["fresh_miss", "network_refresh"])
        XCTAssertFalse(events.contains { $0.outcome == "fresh_hit" })
    }

    func test_getMyPageInfo_returnsBoundedStaleCacheWhenNetworkFails() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "stale"), age: 60 * 10)
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(error: NetworkError.timeout)
        let sut: UserRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: UserMyPageEntity = try await sut.getMyPageInfo()
        let myPageMaxAgeCalls: [TimeInterval?] = await cacheStore.myPageMaxAgeCalls()

        XCTAssertEqual(result.name, "stale")
        XCTAssertEqual(networkService.requestedPaths, ["/members"])
        XCTAssertEqual(myPageMaxAgeCalls, [60 * 5, 60 * 60 * 24])
    }

    func test_getMyPageInfo_keepsErrorPathWhenStaleFallbackWindowExpired() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "expired"), age: (60 * 60 * 24) + 1)
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(error: NetworkError.timeout)
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        do {
            _ = try await sut.getMyPageInfo()
            XCTFail("Expected network error when stale cache is beyond fallback window")
        } catch let error as NetworkError {
            guard case .timeout = error else {
                return XCTFail("Expected timeout error, got \(error)")
            }

            let myPageMaxAgeCalls: [TimeInterval?] = await cacheStore.myPageMaxAgeCalls()
            let events: [RepositoryCacheMetricEvent] = metricsRecorder.events()

            XCTAssertEqual(networkService.requestedPaths, ["/members"])
            XCTAssertEqual(myPageMaxAgeCalls, [60 * 5, 60 * 60 * 24])
            XCTAssertEqual(events.map(\.outcome), ["fresh_miss"])
            XCTAssertFalse(events.contains { $0.outcome == "stale_fallback" })
        }
    }

    func test_getMyPageInfo_rethrowsUnauthorizedWithoutStaleFallback() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "stale"), age: 60 * 10)
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(
            error: NetworkError.unauthorized(message: "expired")
        )
        let sut: UserRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getMyPageInfo()
            XCTFail("Expected unauthorized error without stale fallback")
        } catch let error as NetworkError {
            guard case .unauthorized = error else {
                return XCTFail("Expected unauthorized error, got \(error)")
            }
            let myPageMaxAgeCalls: [TimeInterval?] = await cacheStore.myPageMaxAgeCalls()
            XCTAssertEqual(myPageMaxAgeCalls, [60 * 5])
        }
    }

    func test_getMyPageInfo_rethrowsDecodingErrorWithoutStaleFallback() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setMyPageInfo(makeMyPageEntity(name: "stale"), age: 60 * 10)
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService(
            error: NetworkError.decodingError(message: "schema")
        )
        let sut: UserRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getMyPageInfo()
            XCTFail("Expected decoding error without stale fallback")
        } catch let error as NetworkError {
            guard case .decodingError = error else {
                return XCTFail("Expected decoding error, got \(error)")
            }
            let myPageMaxAgeCalls: [TimeInterval?] = await cacheStore.myPageMaxAgeCalls()
            XCTAssertEqual(myPageMaxAgeCalls, [60 * 5])
        }
    }

    func test_putMyInfo_propagatesCacheClearFailureAfterSuccessfulMutation() async throws {
        let cacheStore: FakeUserDomainCacheStore = FakeUserDomainCacheStore()
        await cacheStore.setClearError(CacheClearError.clearFailed)
        let networkService: CacheFakeUserNetworkService = CacheFakeUserNetworkService()
        let sut: UserRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            try await sut.putMyInfo(makeEditUserInfoEntity())
            XCTFail("Expected cache clear failure")
        } catch {
            let clearCalls: [String] = await cacheStore.clearCalls()
            XCTAssertEqual(error as? CacheClearError, .clearFailed)
            XCTAssertEqual(networkService.requestedPaths, ["/members"])
            XCTAssertEqual(clearCalls, ["session-A"])
        }
    }

    func test_domainCacheStore_overwritesMyPageSnapshotWithinNamespaceAndKeepsOtherNamespacesIsolated() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("UserDomainCacheStoreTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let dateProvider: MutableDateProvider = MutableDateProvider(Date(timeIntervalSince1970: 1_700_000_000))
        let sut: UserDomainCacheStore = UserDomainCacheStore(
            baseDirectory: baseDirectory,
            maxEntryCount: 1,
            maxSnapshotAge: 60 * 60,
            now: { dateProvider.now() }
        )

        try await sut.saveMyPageInfo(makeMyPageEntity(name: "old"), namespace: "session-A")
        dateProvider.current = dateProvider.current.addingTimeInterval(10)
        try await sut.saveMyPageInfo(makeMyPageEntity(name: "other"), namespace: "session-B")
        dateProvider.current = dateProvider.current.addingTimeInterval(10)
        try await sut.saveMyPageInfo(makeMyPageEntity(name: "new"), namespace: "session-A")

        let old: UserMyPageEntity? = try await sut.loadMyPageInfo(namespace: "session-A", maxAge: nil)
        let otherNamespace: UserMyPageEntity? = try await sut.loadMyPageInfo(namespace: "session-B", maxAge: nil)
        XCTAssertEqual(old?.name, "new")
        XCTAssertEqual(otherNamespace?.name, "other")
    }

}

private extension UserRepositoryCacheTests {
    func makeSUT(
        networkService: CacheFakeUserNetworkService,
        cacheStore: FakeUserDomainCacheStore,
        sessionTokenClient: SessionTokenClient = .init(readSessionId: { "session-A" }),
        cacheMetricsRecorder: RepositoryCacheMetricsRecorder = .noop,
        sessionCacheClient: SessionDomainCacheClient = .noop,
        cachePolicyEnvironment: @escaping @Sendable () -> [String: String] = {
            ProcessInfo.processInfo.environment
        }
    ) -> UserRepositoryImpl {
        UserRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: sessionTokenClient,
            cacheMetricsRecorder: cacheMetricsRecorder,
            sessionCacheClient: sessionCacheClient,
            cacheFreshTimeInterval: 60 * 5,
            cacheStaleFallbackTimeInterval: 60 * 60 * 24,
            cachePolicyEnvironment: cachePolicyEnvironment
        )
    }
}

private actor FakeUserDomainCacheStore: UserDomainCacheStoring {
    private struct CachedValue<Value> {
        let value: Value
        let age: TimeInterval
    }

    private var myPageInfo: CachedValue<UserMyPageEntity>?
    private var namespace: String?
    private var myPageMaxAges: [TimeInterval?] = []
    private var clearedNamespaces: [String] = []
    private var clearError: Error?

    func setMyPageInfo(_ entity: UserMyPageEntity, age: TimeInterval = 0) {
        myPageInfo = .init(value: entity, age: age)
    }

    func lastNamespace() -> String? {
        namespace
    }

    func savedMyPageInfo() -> UserMyPageEntity? {
        myPageInfo?.value
    }

    func myPageMaxAgeCalls() -> [TimeInterval?] {
        myPageMaxAges
    }

    func clearCalls() -> [String] {
        clearedNamespaces
    }

    func setClearError(_ error: Error) {
        clearError = error
    }

    func loadMyPageInfo(namespace: String, maxAge: TimeInterval?) async throws -> UserMyPageEntity? {
        self.namespace = namespace
        myPageMaxAges.append(maxAge)
        return cachedValue(myPageInfo, maxAge: maxAge)
    }

    func saveMyPageInfo(_ entity: UserMyPageEntity, namespace: String) async throws {
        self.namespace = namespace
        myPageInfo = .init(value: entity, age: 0)
    }

    func clear(namespace: String) async throws {
        clearedNamespaces.append(namespace)
        if let clearError {
            throw clearError
        }
        myPageInfo = nil
    }

    private func cachedValue<Value>(
        _ cached: CachedValue<Value>?,
        maxAge: TimeInterval?
    ) -> Value? {
        guard let cached else { return nil }
        if let maxAge, cached.age > maxAge { return nil }
        return cached.value
    }
}

private final class MutableDateProvider: @unchecked Sendable {
    var current: Date

    init(_ current: Date) {
        self.current = current
    }

    func now() -> Date {
        current
    }
}

private final class CacheFakeUserNetworkService: NetworkServing {
    private let myPageInfoResultData: Data
    private let error: Error?
    private(set) var requestedPaths: [String] = []

    init(
        myPageInfoResultData: Data = makeMyPageResponseData(name: "network"),
        error: Error? = nil
    ) {
        self.myPageInfoResultData = myPageInfoResultData
        self.error = error
    }

    func request<T>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T where T: Decodable {
        requestedPaths.append(target.path)
        if let error {
            throw error
        }

        let decoder: JSONDecoder = JSONDecoder(setting: .defaultSetting)

        if decodingType == GetMyPageInfoResDTO.self {
            return try decoder.decode(decodingType, from: myPageInfoResultData)
        }

        if decodingType == EmptyResponse.self,
           let response: T = EmptyResponse() as? T {
            return response
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}

private enum CacheClearError: Error, Equatable {
    case clearFailed
}

private func makeMyPageEntity(name: String) -> UserMyPageEntity {
    .init(
        name: name,
        email: "\(name)@example.com",
        profileImageUrl: "https://example.com/\(name).png",
        memberType: .trainee,
        socialType: "KAKAO",
        trainer: nil,
        trainee: .init(
            isConnected: true,
            birthday: "1995-05-15",
            age: 30,
            height: 175,
            weight: 70,
            cautionNote: "무릎 주의",
            ptGoals: ["체중 감량"]
        )
    )
}

private func makeEditUserInfoEntity() -> EditUserInfoEntity {
    .init(
        removeImage: false,
        memberType: .trainee,
        name: "홍길동"
    )
}

private func makeMyPageResponseData(name: String) -> Data {
    Data("""
    {
      "name": "\(name)",
      "email": "\(name)@example.com",
      "profileImageUrl": "https://example.com/\(name).png",
      "memberType": "TRAINEE",
      "socialType": "KAKAO",
      "trainer": null,
      "trainee": {
        "isConnected": true,
        "birthday": "1995-05-15",
        "age": 30,
        "height": 175.0,
        "weight": 70.5,
        "cautionNote": "무릎 주의",
        "ptGoals": ["체중 감량"]
      }
    }
    """.utf8)
}

private final class RepositoryCacheMetricsRecorderSpy: @unchecked Sendable {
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

    func events() -> [RepositoryCacheMetricEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }
}
