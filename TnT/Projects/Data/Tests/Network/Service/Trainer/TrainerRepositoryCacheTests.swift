//
//  TrainerRepositoryCacheTests.swift
//  DataTests
//
//  Created by 박민서 on 3/3/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain

final class TrainerRepositoryCacheTests: XCTestCase {
    func test_trainerHomeWarmFlow_recordsCacheEvidence() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let metricsRecorder: RepositoryCacheMetricsRecorderSpy = RepositoryCacheMetricsRecorderSpy()
        let sut: TrainerRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            cacheMetricsRecorder: metricsRecorder.recorder
        )

        _ = try await sut.getMonthlyLessonList(year: 2026, month: 7)
        _ = try await sut.getDateSessionList(date: "2026-03-24")
        _ = try await sut.getActiveTraineesList()
        _ = try await sut.getConnectedTraineeInfo(trainerId: 1, traineeId: 1)
        let coldRequestCount: Int = networkService.requestedPaths.count

        _ = try await sut.getMonthlyLessonList(year: 2026, month: 7)
        _ = try await sut.getDateSessionList(date: "2026-03-24")
        _ = try await sut.getActiveTraineesList()
        _ = try await sut.getConnectedTraineeInfo(trainerId: 1, traineeId: 1)
        let warmRequestCount: Int = networkService.requestedPaths.count - coldRequestCount

        let events: [RepositoryCacheMetricEvent] = metricsRecorder.events()
        XCTAssertEqual(coldRequestCount, 4)
        XCTAssertEqual(warmRequestCount, 0)
        XCTAssertEqual(events.filter { $0.outcome == "fresh_miss" }.count, 4)
        XCTAssertEqual(events.filter { $0.outcome == "network_refresh" }.count, 4)
        XCTAssertEqual(events.filter { $0.outcome == "fresh_hit" }.count, 4)
    }

    func test_getMonthlyLessonList_returnsFreshCacheWithoutNetworkRequest() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setMonthlyLessons([
            .init(date: try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd)), count: 2)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2026, month: 7)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.count, 2)
        XCTAssertEqual(networkService.requestedPaths, [])
    }

    func test_getMonthlyLessonList_refreshesExpiredFreshEntryAndStoresNewVersion() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setStaleMonthlyLessons([
            .init(date: try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd)), count: 1)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(
            monthlyLessonListResultData: Data("""
            {
              "calendarPtLessonCounts": [
                { "date": "2026-03-24", "count": 4 }
              ]
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let refreshed: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2026, month: 7)
        let reused: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2026, month: 7)

        XCTAssertEqual(refreshed.first?.count, 4)
        XCTAssertEqual(reused.first?.count, 4)
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
    }

    func test_getDateSessionList_savesNetworkResultAndReusesCacheOnSecondCall() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(
            dateSessionListResultData: Data("""
            {
              "count": 1,
              "date": "2026-03-24",
              "lessons": [
                {
                  "ptLessonId": "lesson-1",
                  "traineeId": "trainee-1",
                  "traineeName": "민지",
                  "traineeProfileImageUrl": "https://example.com/trainee.png",
                  "session": 4,
                  "startTime": "2026-03-24T09:00:00Z",
                  "endTime": "2026-03-24T10:00:00Z",
                  "isCompleted": false
                }
              ]
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let first: GetDateSessionListEntity = try await sut.getDateSessionList(date: "2026-03-24")
        let second: GetDateSessionListEntity = try await sut.getDateSessionList(date: "2026-03-24")

        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(second.lessons.first?.traineeName, "민지")
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/2026-03-24"])
    }

    func test_getDateSessionList_measurementBypass_ignoresFreshCacheWithoutBypassingMonthlyCache() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let cacheEnabled: TrainerRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore
        )

        _ = try await cacheEnabled.getDateSessionList(date: "2026-03-24")
        _ = try await cacheEnabled.getMonthlyLessonList(year: 2026, month: 7)

        let bypass: TrainerRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            shouldBypassDateSessionCacheRead: { true }
        )
        _ = try await bypass.getDateSessionList(date: "2026-03-24")
        _ = try await bypass.getMonthlyLessonList(year: 2026, month: 7)

        XCTAssertEqual(
            networkService.requestedPaths,
            [
                "/lessons/2026-03-24",
                "/lessons/calendar",
                "/lessons/2026-03-24"
            ]
        )
    }

    func test_getMonthlyLessonList_returnsStaleCacheWhenNetworkFails() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setStaleMonthlyLessons([
            .init(date: try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd)), count: 3)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2026, month: 7)

        XCTAssertEqual(result.first?.count, 3)
        let maxAgeCalls: [TimeInterval?] = await cacheStore.monthlyLessonMaxAgeCalls()
        XCTAssertEqual(maxAgeCalls, [60 * 5, 60 * 60 * 24])
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
    }

    func test_getMonthlyLessonList_rethrowsNetworkErrorWhenStaleCacheExceededFallbackWindow() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setMonthlyLessons(
            [.init(date: try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd)), count: 3)],
            age: 60 * 60 * 48
        )
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getMonthlyLessonList(year: 2026, month: 7)
            XCTFail("Expected network error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
            let maxAgeCalls: [TimeInterval?] = await cacheStore.monthlyLessonMaxAgeCalls()
            XCTAssertEqual(maxAgeCalls, [60 * 5, 60 * 60 * 24])
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_getMonthlyLessonList_bypassesCacheWhenSessionNamespaceIsUnavailable() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setMonthlyLessons([
            .init(date: try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd)), count: 9)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { nil })
        )

        let result: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2026, month: 7)
        let lastNamespace: String? = await cacheStore.lastNamespace()

        XCTAssertEqual(result.first?.count, 1)
        XCTAssertEqual(lastNamespace, nil)
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
    }

    func test_getMonthlyLessonList_rethrowsNetworkErrorWhenNoStaleCacheExists() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getMonthlyLessonList(year: 2026, month: 7)
            XCTFail("Expected network error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
            XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_getMonthlyLessonList_rethrowsUnauthorizedWithoutStaleFallback() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setStaleMonthlyLessons([
            .init(date: try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd)), count: 3)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(
            error: NetworkError.unauthorized(message: "expired")
        )
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getMonthlyLessonList(year: 2026, month: 7)
            XCTFail("Expected unauthorized error without stale fallback")
        } catch let error as NetworkError {
            guard case .unauthorized = error else {
                return XCTFail("Expected unauthorized error, got \(error)")
            }
            let maxAgeCalls: [TimeInterval?] = await cacheStore.monthlyLessonMaxAgeCalls()
            XCTAssertEqual(maxAgeCalls, [60 * 5])
        }
    }

    func test_getMonthlyLessonList_rethrowsDecodingErrorWithoutStaleFallback() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setStaleMonthlyLessons([
            .init(date: try XCTUnwrap("2026-03-24".toDate(format: .yyyyMMdd)), count: 3)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(
            error: NetworkError.decodingError(message: "schema")
        )
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getMonthlyLessonList(year: 2026, month: 7)
            XCTFail("Expected decoding error without stale fallback")
        } catch let error as NetworkError {
            guard case .decodingError = error else {
                return XCTFail("Expected decoding error, got \(error)")
            }
            let maxAgeCalls: [TimeInterval?] = await cacheStore.monthlyLessonMaxAgeCalls()
            XCTAssertEqual(maxAgeCalls, [60 * 5])
        }
    }

    func test_getDateSessionList_rethrowsNetworkErrorWhenNoStaleCacheExists() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getDateSessionList(date: "2026-03-24")
            XCTFail("Expected network error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
            XCTAssertEqual(networkService.requestedPaths, ["/lessons/2026-03-24"])
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_getActiveTraineesList_rethrowsNetworkErrorWhenNoStaleCacheExists() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getActiveTraineesList()
            XCTFail("Expected network error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
            XCTAssertEqual(networkService.requestedPaths, ["/active-trainees"])
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_getConnectedTraineeInfo_rethrowsNetworkErrorWhenNoStaleCacheExists() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getConnectedTraineeInfo(trainerId: 1, traineeId: 1)
            XCTFail("Expected network error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
            XCTAssertEqual(networkService.requestedPaths, ["/first-connected-trainee"])
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_getActiveTraineesList_usesSessionNamespaceForCache() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setActiveTrainees(.init(trainees: [
            .init(
                id: 1,
                name: "민지",
                profileImageUrl: "https://example.com/trainee.png",
                finishedPtCount: 2,
                totalPtCount: 10,
                memo: "무릎 주의",
                ptGoals: ["근력"]
            )
        ]))
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: GetActiveTraineesListResEntity = try await sut.getActiveTraineesList()
        let lastNamespace: String? = await cacheStore.lastNamespace()

        XCTAssertEqual(result.trainees.first?.name, "민지")
        XCTAssertEqual(lastNamespace, "session-A")
        XCTAssertEqual(networkService.requestedPaths, [])
    }

    func test_mutationsClearTrainerCacheNamespace() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        try await sut.postLesson(.init(start: "2026-03-24T09:00:00Z", end: "2026-03-24T10:00:00Z", traineeId: 1))
        try await sut.putCompleteLesson(lessonId: 1)
        let clearCalls: [String] = await cacheStore.clearCalls()

        XCTAssertEqual(clearCalls, ["session-A", "session-A"])
    }

    func test_postLesson_rethrowsCacheClearFailureAfterNetworkSuccess() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setClearError(URLError(.cannotWriteToFile))
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            try await sut.postLesson(.init(start: "2026-03-24T09:00:00Z", end: "2026-03-24T10:00:00Z", traineeId: 1))
            XCTFail("Expected cache clear failure")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotWriteToFile)
            XCTAssertEqual(networkService.requestedPaths, ["lessons"])
            let clearCalls: [String] = await cacheStore.clearCalls()
            XCTAssertEqual(clearCalls, ["session-A"])
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_domainCacheStore_prunesOldestSnapshotWhenNamespaceCapacityIsExceeded() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrainerDomainCacheStoreTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let dateProvider: MutableDateProvider = MutableDateProvider(
            Date(timeIntervalSince1970: 1_700_000_000)
        )
        let sut: TrainerDomainCacheStore = TrainerDomainCacheStore(
            baseDirectory: baseDirectory,
            maxEntryCount: 1,
            now: { dateProvider.now() }
        )
        let januaryDate: Date = try XCTUnwrap("2026-01-07".toDate(format: .yyyyMMdd))
        let februaryDate: Date = try XCTUnwrap("2026-02-14".toDate(format: .yyyyMMdd))

        try await sut.saveMonthlyLessonList(
            [.init(date: januaryDate, count: 1)],
            namespace: "session-A",
            year: 2026,
            month: 1
        )
        dateProvider.current = dateProvider.current.addingTimeInterval(1)
        try await sut.saveMonthlyLessonList(
            [.init(date: februaryDate, count: 2)],
            namespace: "session-A",
            year: 2026,
            month: 2
        )

        let expired: [DailyLessonCountEntity]? = try await sut.loadMonthlyLessonList(
            namespace: "session-A",
            year: 2026,
            month: 1,
            maxAge: nil
        )
        let retained: [DailyLessonCountEntity]? = try await sut.loadMonthlyLessonList(
            namespace: "session-A",
            year: 2026,
            month: 2,
            maxAge: nil
        )
        XCTAssertNil(expired)
        XCTAssertEqual(retained?.first?.count, 2)
    }
}

private extension TrainerRepositoryCacheTests {
    func makeSUT(
        networkService: CacheFakeTrainerNetworkService,
        cacheStore: FakeTrainerDomainCacheStore,
        sessionTokenClient: SessionTokenClient = .init(readSessionId: { "session-A" }),
        cacheMetricsRecorder: RepositoryCacheMetricsRecorder = .noop,
        shouldBypassDateSessionCacheRead: @escaping @Sendable () -> Bool = { false }
    ) -> TrainerRepositoryImpl {
        TrainerRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: sessionTokenClient,
            cacheMetricsRecorder: cacheMetricsRecorder,
            cacheFreshTimeInterval: 60 * 5,
            shouldBypassDateSessionCacheRead: shouldBypassDateSessionCacheRead
        )
    }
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

private actor FakeTrainerDomainCacheStore: TrainerDomainCacheStoring {
    private struct CachedValue<Value> {
        let value: Value
        let age: TimeInterval
    }

    private var monthlyLessons: CachedValue<[DailyLessonCountEntity]>?
    private var dateSessionList: CachedValue<GetDateSessionListEntity>?
    private var activeTrainees: CachedValue<GetActiveTraineesListResEntity>?
    private var connectedTraineeInfo: CachedValue<ConnectedTraineeInfoEntity>?
    private var namespace: String?
    private var clearedNamespaces: [String] = []
    private var monthlyLessonMaxAges: [TimeInterval?] = []
    private var clearError: Error?

    func setMonthlyLessons(_ lessons: [DailyLessonCountEntity]) {
        setMonthlyLessons(lessons, age: 0)
    }

    func setMonthlyLessons(_ lessons: [DailyLessonCountEntity], age: TimeInterval) {
        monthlyLessons = .init(value: lessons, age: age)
    }

    func setStaleMonthlyLessons(_ lessons: [DailyLessonCountEntity]) {
        monthlyLessons = .init(value: lessons, age: 60 * 10)
    }

    func setActiveTrainees(_ entity: GetActiveTraineesListResEntity) {
        activeTrainees = .init(value: entity, age: 0)
    }

    func lastNamespace() -> String? {
        namespace
    }

    func clearCalls() -> [String] {
        clearedNamespaces
    }

    func monthlyLessonMaxAgeCalls() -> [TimeInterval?] {
        monthlyLessonMaxAges
    }

    func setClearError(_ error: Error) {
        clearError = error
    }

    func loadMonthlyLessonList(namespace: String, year: Int, month: Int, maxAge: TimeInterval?) async throws -> [DailyLessonCountEntity]? {
        self.namespace = namespace
        monthlyLessonMaxAges.append(maxAge)
        return cachedValue(monthlyLessons, maxAge: maxAge)
    }

    func saveMonthlyLessonList(_ lessons: [DailyLessonCountEntity], namespace: String, year: Int, month: Int) async throws {
        self.namespace = namespace
        monthlyLessons = .init(value: lessons, age: 0)
    }

    func loadDateSessionList(namespace: String, date: String, maxAge: TimeInterval?) async throws -> GetDateSessionListEntity? {
        self.namespace = namespace
        return cachedValue(dateSessionList, maxAge: maxAge)
    }

    func saveDateSessionList(_ entity: GetDateSessionListEntity, namespace: String, date: String) async throws {
        self.namespace = namespace
        dateSessionList = .init(value: entity, age: 0)
    }

    func loadActiveTraineesList(namespace: String, maxAge: TimeInterval?) async throws -> GetActiveTraineesListResEntity? {
        self.namespace = namespace
        return cachedValue(activeTrainees, maxAge: maxAge)
    }

    func saveActiveTraineesList(_ entity: GetActiveTraineesListResEntity, namespace: String) async throws {
        self.namespace = namespace
        activeTrainees = .init(value: entity, age: 0)
    }

    func loadConnectedTraineeInfo(
        namespace: String,
        trainerId: Int64,
        traineeId: Int64,
        maxAge: TimeInterval?
    ) async throws -> ConnectedTraineeInfoEntity? {
        self.namespace = namespace
        return cachedValue(connectedTraineeInfo, maxAge: maxAge)
    }

    func saveConnectedTraineeInfo(
        _ entity: ConnectedTraineeInfoEntity,
        namespace: String,
        trainerId: Int64,
        traineeId: Int64
    ) async throws {
        self.namespace = namespace
        connectedTraineeInfo = .init(value: entity, age: 0)
    }

    func clear(namespace: String) async throws {
        clearedNamespaces.append(namespace)
        if let clearError {
            throw clearError
        }
        monthlyLessons = nil
        dateSessionList = nil
        activeTrainees = nil
        connectedTraineeInfo = nil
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

private final class CacheFakeTrainerNetworkService: NetworkServing {
    private let dateSessionListResultData: Data
    private let monthlyLessonListResultData: Data
    private let activeTraineesListResultData: Data
    private let connectedTraineeInfoResultData: Data
    private let error: Error?
    private(set) var requestedPaths: [String] = []

    init(
        dateSessionListResultData: Data = Data("""
        {
          "count": 0,
          "date": "2026-03-24",
          "lessons": []
        }
        """.utf8),
        monthlyLessonListResultData: Data = Data("""
        {
          "calendarPtLessonCounts": [
            { "date": "2026-03-24", "count": 1 }
          ]
        }
        """.utf8),
        activeTraineesListResultData: Data = Data("""
        {
          "trainees": []
        }
        """.utf8),
        connectedTraineeInfoResultData: Data = Data("""
        {
          "trainer": {
            "trainerName": "",
            "trainerProfileImageUrl": ""
          },
          "trainee": {
            "traineeName": "",
            "traineeProfileImageUrl": "",
            "age": null,
            "height": null,
            "weight": null,
            "ptGoal": null,
            "cautionNote": null
          }
        }
        """.utf8),
        error: Error? = nil
    ) {
        self.dateSessionListResultData = dateSessionListResultData
        self.monthlyLessonListResultData = monthlyLessonListResultData
        self.activeTraineesListResultData = activeTraineesListResultData
        self.connectedTraineeInfoResultData = connectedTraineeInfoResultData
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

        if decodingType == GetMonthlyLessonListResDTO.self {
            return try decoder.decode(decodingType, from: monthlyLessonListResultData)
        }

        if decodingType == GetDateSessionListDTO.self {
            return try decoder.decode(decodingType, from: dateSessionListResultData)
        }

        if decodingType == GetActiveTraineesListResDTO.self {
            return try decoder.decode(decodingType, from: activeTraineesListResultData)
        }

        if decodingType == GetConnectedTraineeInfoResponseDTO.self {
            return try decoder.decode(decodingType, from: connectedTraineeInfoResultData)
        }

        if decodingType == EmptyResponse.self,
           let response: T = EmptyResponse() as? T {
            return response
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
