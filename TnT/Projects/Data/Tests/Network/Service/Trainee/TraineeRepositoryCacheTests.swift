//
//  TraineeRepositoryCacheTests.swift
//  DataTests
//
//  Created by 박민서 on 2/17/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain

final class TraineeRepositoryCacheTests: XCTestCase {
    #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    func test_screenMeasurementBypass_readsNetworkEveryTimeAndKeepsWritingSnapshots() async throws {
        let measuredPhaseKey: String = "TNT_SCREEN_CACHE_PERFORMANCE_MEASURED_PHASE_ACTIVE"
        UserDefaults.standard.set(true, forKey: measuredPhaseKey)
        defer { UserDefaults.standard.removeObject(forKey: measuredPhaseKey) }

        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            activeDateListResultData: Data("""
            {"ptLessonDates":["2026-03-24"]}
            """.utf8),
            activeDateDetailResultData: Data("""
            {
              "date":"2026-03-24",
              "ptInfo":null,
              "diets":[{
                "dietId":101,
                "date":"2026-03-24T11:00:00Z",
                "dietImageUrl":"http://fixture.example/images/diet-101.png",
                "dietType":"BREAKFAST",
                "memo":"아침 식단"
              }]
            }
            """.utf8),
            dietRecordDetailResultData: Data("""
            {
              "dietId":101,
              "date":"2026-03-24T11:00:00Z",
              "dietImageUrl":"http://fixture.example/images/diet-101.png",
              "dietType":"BREAKFAST",
              "memo":"아침 식단"
            }
            """.utf8)
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let environment: [String: String] = screenMeasurementEnvironment(variant: "cache-bypass")
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { nil }),
            cacheMetricsRecorder: metricsRecorder.recorder,
            cachePolicyEnvironment: { environment }
        )

        for _ in 0..<2 {
            _ = try await sut.getActiveDateList(startDate: "20260301", endDate: "20260330")
            _ = try await sut.getActiveDateDetail(date: "20260324")
            _ = try await sut.getDietRecordDetail(dietId: 101)
        }

        XCTAssertEqual(networkService.requestedPaths.count, 6)
        XCTAssertEqual(metricsRecorder.events().filter { $0.outcome == "bypass" }.count, 6)
        let savedActiveDates: [Date]? = await cacheStore.activeDateList(
            namespace: "screen-cache-measurement",
            startDate: "20260301",
            endDate: "20260330"
        )
        let savedActiveDateDetail: TraineeActiveDateDetailEntity? = await cacheStore.activeDateDetail(
            namespace: "screen-cache-measurement",
            date: "20260324"
        )
        let savedDietRecordDetail: RecordListItemEntity? = await cacheStore.dietRecordDetail(
            namespace: "screen-cache-measurement",
            dietId: 101
        )
        XCTAssertNotNil(savedActiveDates)
        XCTAssertNotNil(savedActiveDateDetail)
        XCTAssertNotNil(savedDietRecordDetail)
    }
    #endif

    func test_traineeDietWarmFlow_recordsCacheEvidence() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            activeDateListResultData: Data("""
            {
              "ptLessonDates": ["2025-01-17"]
            }
            """.utf8),
            activeDateDetailResultData: Data("""
            {
              "date": "2025-01-17",
              "ptInfo": null,
              "diets": [
                {
                  "dietId": 3,
                  "date": "2025-01-17T08:00:00Z",
                  "dietImageUrl": "https://example.com/breakfast.png",
                  "dietType": "BREAKFAST",
                  "memo": "오트밀"
                }
              ]
            }
            """.utf8),
            dietRecordDetailResultData: Data("""
            {
              "dietId": 3,
              "date": "2025-01-17T08:00:00Z",
              "dietImageUrl": "https://example.com/breakfast.png",
              "dietType": "BREAKFAST",
              "memo": "오트밀"
            }
            """.utf8)
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" }),
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        _ = try await sut.getActiveDateList(startDate: "2025-01-01", endDate: "2025-01-31")
        _ = try await sut.getActiveDateDetail(date: "2025-01-17")
        _ = try await sut.getDietRecordDetail(dietId: 3)
        let coldRequestCount: Int = networkService.requestedPaths.count

        _ = try await sut.getActiveDateList(startDate: "2025-01-01", endDate: "2025-01-31")
        _ = try await sut.getActiveDateDetail(date: "2025-01-17")
        _ = try await sut.getDietRecordDetail(dietId: 3)
        let warmRequestCount: Int = networkService.requestedPaths.count - coldRequestCount

        let events: [RepositoryCacheMetricEvent] = metricsRecorder.events()
        XCTAssertEqual(coldRequestCount, 3)
        XCTAssertEqual(warmRequestCount, 0)
        XCTAssertEqual(events.filter { $0.outcome == "fresh_miss" }.count, 3)
        XCTAssertEqual(events.filter { $0.outcome == "network_refresh" }.count, 3)
        XCTAssertEqual(events.filter { $0.outcome == "fresh_hit" }.count, 3)
    }

    func test_postTraineeDietRecord_usesMultipartRequestPayload() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService()
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )
        let imageData: Data = Data([0x01, 0x02, 0x03])

        try await sut.postTraineeDietRecord(
            .init(
                date: "2025-01-17T08:30:00Z",
                dietType: "breakfast",
                memo: "오트밀"
            ),
            imgData: imageData
        )

        XCTAssertEqual(networkService.requestedPaths, ["/diets"])
        XCTAssertEqual(networkService.lastJSONBody?["date"] as? String, "2025-01-17T08:30:00Z")
        XCTAssertEqual(networkService.lastJSONBody?["dietType"] as? String, "breakfast")
        XCTAssertEqual(networkService.lastJSONBody?["memo"] as? String, "오트밀")
        XCTAssertEqual(networkService.lastMultipartFiles.count, 1)
        XCTAssertEqual(networkService.lastMultipartFiles.first?.fieldName, "dietImage")
        XCTAssertEqual(networkService.lastMultipartFiles.first?.fileName, "dietImage.png")
        XCTAssertEqual(networkService.lastMultipartFiles.first?.mimeType, "image/png")
        XCTAssertEqual(networkService.lastMultipartFiles.first?.data, imageData)
        let clearedNamespaces: [String] = await cacheStore.clearedNamespaces
        XCTAssertEqual(clearedNamespaces, ["session-A"])
    }

    func test_postTraineeDietRecord_skipsCacheClearWhenSessionNamespaceIsUnavailable() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService()
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { nil })
        )

        try await sut.postTraineeDietRecord(
            .init(
                date: "2025-01-17T08:30:00Z",
                dietType: "breakfast",
                memo: "오트밀"
            ),
            imgData: nil
        )

        let clearedNamespaces: [String] = await cacheStore.clearedNamespaces
        XCTAssertEqual(clearedNamespaces, [])
    }

    func test_getActiveDateList_returnsFreshCacheWithoutNetworkRequest() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService()
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let cachedDates: [Date] = [
            try XCTUnwrap("2025-01-17".toDate(format: .yyyyMMdd))
        ]
        await cacheStore.setActiveDateList(
            cachedDates,
            namespace: "session-A",
            startDate: "2025-01-01",
            endDate: "2025-01-31",
            isFresh: true
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        let result: [Date] = try await sut.getActiveDateList(
            startDate: "2025-01-01",
            endDate: "2025-01-31"
        )

        XCTAssertEqual(result.map { $0.toString(format: .yyyyMMdd) }, ["2025-01-17"])
        XCTAssertEqual(networkService.requestedPaths, [])
    }

    func test_getActiveDateList_bypassesCacheWhenSessionNamespaceIsUnavailable() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            activeDateListResultData: Data("""
            {
              "ptLessonDates": ["2025-01-20"]
            }
            """.utf8)
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let cachedDates: [Date] = [
            try XCTUnwrap("2025-01-17".toDate(format: .yyyyMMdd))
        ]
        await cacheStore.setActiveDateList(
            cachedDates,
            namespace: "session-A",
            startDate: "2025-01-01",
            endDate: "2025-01-31",
            isFresh: true
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { nil })
        )

        let result: [Date] = try await sut.getActiveDateList(
            startDate: "2025-01-01",
            endDate: "2025-01-31"
        )

        let savedWithoutNamespace: [Date]? = await cacheStore.activeDateList(
            namespace: "",
            startDate: "2025-01-01",
            endDate: "2025-01-31"
        )
        XCTAssertEqual(result.map { $0.toString(format: .yyyyMMdd) }, ["2025-01-20"])
        XCTAssertNil(savedWithoutNamespace)
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
    }

    func test_getActiveDateDetail_savesNetworkResultInCache() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            activeDateDetailResultData: Data("""
            {
              "date": "2025-01-17",
              "ptInfo": null,
              "diets": [
                {
                  "dietId": 3,
                  "date": "2025-01-17T08:00:00Z",
                  "dietImageUrl": "https://example.com/breakfast.png",
                  "dietType": "BREAKFAST",
                  "memo": "오트밀"
                }
              ]
            }
            """.utf8)
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        _ = try await sut.getActiveDateDetail(date: "2025-01-17")

        let cached: TraineeActiveDateDetailEntity? = await cacheStore.activeDateDetail(
            namespace: "session-A",
            date: "2025-01-17"
        )
        XCTAssertEqual(cached?.date, "2025-01-17")
        XCTAssertEqual(cached?.records.first?.title, "오트밀")
        XCTAssertEqual(networkService.requestedPaths, ["/calendar/2025-01-17"])
    }

    func test_getDietRecordDetail_returnsFreshCacheWithoutNetworkRequest() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService()
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let cachedRecord: RecordListItemEntity = .init(
            id: 9,
            type: .diet(type: .lunch),
            date: "2025-01-17T12:30:00Z".toDate(format: .ISO8601),
            title: "캐시 샐러드",
            hasFeedBack: false,
            imageUrl: "https://example.com/cached-lunch.png"
        )
        await cacheStore.setDietRecordDetail(
            cachedRecord,
            namespace: "session-A",
            dietId: 9,
            isFresh: true
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        let result: RecordListItemEntity = try await sut.getDietRecordDetail(dietId: 9)

        XCTAssertEqual(result.title, "캐시 샐러드")
        XCTAssertEqual(result.imageUrl, "https://example.com/cached-lunch.png")
        XCTAssertEqual(networkService.requestedPaths, [])
    }

    func test_getActiveDateDetail_returnsStaleCacheWhenNetworkFails() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            throwingPaths: ["/calendar/2025-01-17"],
            throwingError: NetworkError.timeout
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        let staleEntity: TraineeActiveDateDetailEntity = .init(
            date: "2025-01-17",
            sessionInfo: nil,
            records: [
                .init(
                    id: 3,
                    type: .diet(type: .breakfast),
                    date: "2025-01-17T08:00:00Z".toDate(format: .ISO8601),
                    title: "오프라인 오트밀",
                    hasFeedBack: false,
                    imageUrl: nil
                )
            ]
        )
        await cacheStore.setActiveDateDetail(
            staleEntity,
            namespace: "session-A",
            date: "2025-01-17",
            isFresh: false
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        let result: TraineeActiveDateDetailEntity = try await sut.getActiveDateDetail(date: "2025-01-17")

        XCTAssertEqual(result.records.first?.title, "오프라인 오트밀")
        let maxAgeCalls: [TimeInterval?] = await cacheStore.activeDateDetailMaxAgeCalls()
        XCTAssertEqual(maxAgeCalls, [60 * 5, 60 * 60 * 24])
        XCTAssertEqual(networkService.requestedPaths, ["/calendar/2025-01-17"])
    }

    func test_getActiveDateDetail_rethrowsNetworkErrorWhenStaleCacheExceededFallbackWindow() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            throwingPaths: ["/calendar/2025-01-17"],
            throwingError: NetworkError.timeout
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        await cacheStore.setActiveDateDetail(
            .init(date: "2025-01-17", sessionInfo: nil, records: []),
            namespace: "session-A",
            date: "2025-01-17",
            age: 60 * 60 * 48
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        do {
            _ = try await sut.getActiveDateDetail(date: "2025-01-17")
            XCTFail("Expected network error")
        } catch let error as NetworkError {
            guard case .timeout = error else {
                return XCTFail("Expected timeout error, got \(error)")
            }
            let maxAgeCalls: [TimeInterval?] = await cacheStore.activeDateDetailMaxAgeCalls()
            XCTAssertEqual(maxAgeCalls, [60 * 5, 60 * 60 * 24])
        } catch {
            XCTFail("Expected NetworkError.timeout, got \(error)")
        }
    }

    func test_getActiveDateDetail_rethrowsUnauthorizedWithoutStaleFallback() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            throwingPaths: ["/calendar/2025-01-17"],
            throwingError: NetworkError.unauthorized(message: "expired")
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        await cacheStore.setActiveDateDetail(
            .init(date: "2025-01-17", sessionInfo: nil, records: []),
            namespace: "session-A",
            date: "2025-01-17",
            isFresh: false
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        do {
            _ = try await sut.getActiveDateDetail(date: "2025-01-17")
            XCTFail("Expected unauthorized error without stale fallback")
        } catch let error as NetworkError {
            guard case .unauthorized = error else {
                return XCTFail("Expected unauthorized error, got \(error)")
            }
            let maxAgeCalls: [TimeInterval?] = await cacheStore.activeDateDetailMaxAgeCalls()
            XCTAssertEqual(maxAgeCalls, [60 * 5])
        }
    }

    func test_getActiveDateDetail_rethrowsDecodingErrorWithoutStaleFallback() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            throwingPaths: ["/calendar/2025-01-17"],
            throwingError: NetworkError.decodingError(message: "schema")
        )
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        await cacheStore.setActiveDateDetail(
            .init(date: "2025-01-17", sessionInfo: nil, records: []),
            namespace: "session-A",
            date: "2025-01-17",
            isFresh: false
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        do {
            _ = try await sut.getActiveDateDetail(date: "2025-01-17")
            XCTFail("Expected decoding error without stale fallback")
        } catch let error as NetworkError {
            guard case .decodingError = error else {
                return XCTFail("Expected decoding error, got \(error)")
            }
            let maxAgeCalls: [TimeInterval?] = await cacheStore.activeDateDetailMaxAgeCalls()
            XCTAssertEqual(maxAgeCalls, [60 * 5])
        }
    }

    func test_postTraineeDietRecord_rethrowsCacheClearFailureAfterNetworkSuccess() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService()
        let cacheStore: FakeTraineeDomainCacheStore = FakeTraineeDomainCacheStore()
        await cacheStore.setClearError(URLError(.cannotWriteToFile))
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" })
        )

        do {
            try await sut.postTraineeDietRecord(
                .init(
                    date: "2025-01-17T08:30:00Z",
                    dietType: "breakfast",
                    memo: "오트밀"
                ),
                imgData: nil
            )
            XCTFail("Expected cache clear failure")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotWriteToFile)
            XCTAssertEqual(networkService.requestedPaths, ["/diets"])
            let clearedNamespaces: [String] = await cacheStore.clearedNamespaces
            XCTAssertEqual(clearedNamespaces, ["session-A"])
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_domainCacheStore_prunesExpiredSnapshotsOnSave() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TraineeDomainCacheStoreTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let dateProvider: TraineeCacheDateProvider = TraineeCacheDateProvider(
            Date(timeIntervalSince1970: 1_700_000_000)
        )
        let sut: TraineeDomainCacheStore = TraineeDomainCacheStore(
            baseDirectory: baseDirectory,
            maxSnapshotAge: 60,
            now: { dateProvider.now() }
        )
        let oldDate: Date = try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd))
        let newDate: Date = try XCTUnwrap("2026-03-25".toDate(format: .yyyyMMdd))

        try await sut.saveActiveDateList(
            [oldDate],
            namespace: "session-A",
            startDate: "2026-03-01",
            endDate: "2026-03-30"
        )
        dateProvider.current = dateProvider.current.addingTimeInterval(120)
        try await sut.saveActiveDateList(
            [newDate],
            namespace: "session-A",
            startDate: "2026-03-21",
            endDate: "2026-03-30"
        )

        let expired: [Date]? = try await sut.loadActiveDateList(
            namespace: "session-A",
            startDate: "2026-03-01",
            endDate: "2026-03-30",
            maxAge: nil
        )
        let retained: [Date]? = try await sut.loadActiveDateList(
            namespace: "session-A",
            startDate: "2026-03-21",
            endDate: "2026-03-30",
            maxAge: nil
        )
        XCTAssertNil(expired)
        XCTAssertEqual(retained?.map { $0.toString(format: .yyyyMMdd) }, ["2026-03-25"])
    }
}

#if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
private func screenMeasurementEnvironment(variant: String) -> [String: String] {
    [
        "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "http://fixture.example:3002",
        "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run-1",
        "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "cohort-1",
        "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "diet-reentry",
        "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "diet-reentry-01",
        "TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE": "screen-cache-measurement",
        "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT": variant
    ]
}
#endif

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
