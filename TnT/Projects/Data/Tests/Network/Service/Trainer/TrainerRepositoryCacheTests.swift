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
    func test_getMonthlyLessonList_returnsFreshCacheWithoutNetworkRequest() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setMonthlyLessons([
            .init(date: try XCTUnwrap("2026-07-07".toDate(format: .yyyyMMdd)), count: 2)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2026, month: 7)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.count, 2)
        XCTAssertEqual(networkService.requestedPaths, [])
    }

    func test_getDateSessionList_savesNetworkResultAndReusesCacheOnSecondCall() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(
            dateSessionListResultData: Data("""
            {
              "count": 1,
              "date": "2026-07-07",
              "lessons": [
                {
                  "ptLessonId": "lesson-1",
                  "traineeId": "trainee-1",
                  "traineeName": "민지",
                  "traineeProfileImageUrl": "https://example.com/trainee.png",
                  "session": 4,
                  "startTime": "2026-07-07T09:00:00Z",
                  "endTime": "2026-07-07T10:00:00Z",
                  "isCompleted": false
                }
              ]
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let first: GetDateSessionListEntity = try await sut.getDateSessionList(date: "2026-07-07")
        let second: GetDateSessionListEntity = try await sut.getDateSessionList(date: "2026-07-07")

        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(second.lessons.first?.traineeName, "민지")
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/2026-07-07"])
    }

    func test_getMonthlyLessonList_returnsStaleCacheWhenNetworkFails() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setStaleMonthlyLessons([
            .init(date: try XCTUnwrap("2026-07-07".toDate(format: .yyyyMMdd)), count: 3)
        ])
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        let result: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2026, month: 7)

        XCTAssertEqual(result.first?.count, 3)
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
    }

    func test_getMonthlyLessonList_bypassesCacheWhenSessionNamespaceIsUnavailable() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        await cacheStore.setMonthlyLessons([
            .init(date: try XCTUnwrap("2026-07-07".toDate(format: .yyyyMMdd)), count: 9)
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

    func test_getDateSessionList_rethrowsNetworkErrorWhenNoStaleCacheExists() async throws {
        let cacheStore: FakeTrainerDomainCacheStore = FakeTrainerDomainCacheStore()
        let networkService: CacheFakeTrainerNetworkService = CacheFakeTrainerNetworkService(error: URLError(.timedOut))
        let sut: TrainerRepositoryImpl = makeSUT(networkService: networkService, cacheStore: cacheStore)

        do {
            _ = try await sut.getDateSessionList(date: "2026-07-07")
            XCTFail("Expected network error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
            XCTAssertEqual(networkService.requestedPaths, ["/lessons/2026-07-07"])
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

        try await sut.postLesson(.init(start: "2026-07-07T09:00:00Z", end: "2026-07-07T10:00:00Z", traineeId: 1))
        try await sut.putCompleteLesson(lessonId: 1)
        let clearCalls: [String] = await cacheStore.clearCalls()

        XCTAssertEqual(clearCalls, ["session-A", "session-A"])
    }
}

private extension TrainerRepositoryCacheTests {
    func makeSUT(
        networkService: CacheFakeTrainerNetworkService,
        cacheStore: FakeTrainerDomainCacheStore,
        sessionTokenClient: SessionTokenClient = .init(readSessionId: { "session-A" })
    ) -> TrainerRepositoryImpl {
        TrainerRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: sessionTokenClient,
            cacheFreshTimeInterval: 60 * 5
        )
    }
}

private actor FakeTrainerDomainCacheStore: TrainerDomainCacheStoring {
    private var monthlyLessons: [DailyLessonCountEntity]?
    private var staleMonthlyLessons: [DailyLessonCountEntity]?
    private var dateSessionList: GetDateSessionListEntity?
    private var activeTrainees: GetActiveTraineesListResEntity?
    private var connectedTraineeInfo: ConnectedTraineeInfoEntity?
    private var namespace: String?
    private var clearedNamespaces: [String] = []

    func setMonthlyLessons(_ lessons: [DailyLessonCountEntity]) {
        monthlyLessons = lessons
    }

    func setStaleMonthlyLessons(_ lessons: [DailyLessonCountEntity]) {
        staleMonthlyLessons = lessons
    }

    func setActiveTrainees(_ entity: GetActiveTraineesListResEntity) {
        activeTrainees = entity
    }

    func lastNamespace() -> String? {
        namespace
    }

    func clearCalls() -> [String] {
        clearedNamespaces
    }

    func loadMonthlyLessonList(namespace: String, year: Int, month: Int, maxAge: TimeInterval?) async throws -> [DailyLessonCountEntity]? {
        self.namespace = namespace
        if maxAge == nil {
            return staleMonthlyLessons ?? monthlyLessons
        }
        return monthlyLessons
    }

    func saveMonthlyLessonList(_ lessons: [DailyLessonCountEntity], namespace: String, year: Int, month: Int) async throws {
        self.namespace = namespace
        monthlyLessons = lessons
    }

    func loadDateSessionList(namespace: String, date: String, maxAge: TimeInterval?) async throws -> GetDateSessionListEntity? {
        self.namespace = namespace
        return dateSessionList
    }

    func saveDateSessionList(_ entity: GetDateSessionListEntity, namespace: String, date: String) async throws {
        self.namespace = namespace
        dateSessionList = entity
    }

    func loadActiveTraineesList(namespace: String, maxAge: TimeInterval?) async throws -> GetActiveTraineesListResEntity? {
        self.namespace = namespace
        return activeTrainees
    }

    func saveActiveTraineesList(_ entity: GetActiveTraineesListResEntity, namespace: String) async throws {
        self.namespace = namespace
        activeTrainees = entity
    }

    func loadConnectedTraineeInfo(
        namespace: String,
        trainerId: Int64,
        traineeId: Int64,
        maxAge: TimeInterval?
    ) async throws -> ConnectedTraineeInfoEntity? {
        self.namespace = namespace
        return connectedTraineeInfo
    }

    func saveConnectedTraineeInfo(
        _ entity: ConnectedTraineeInfoEntity,
        namespace: String,
        trainerId: Int64,
        traineeId: Int64
    ) async throws {
        self.namespace = namespace
        connectedTraineeInfo = entity
    }

    func clear(namespace: String) async throws {
        clearedNamespaces.append(namespace)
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
          "date": "2026-07-07",
          "lessons": []
        }
        """.utf8),
        monthlyLessonListResultData: Data = Data("""
        {
          "calendarPtLessonCounts": [
            { "date": "2026-07-07", "count": 1 }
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
