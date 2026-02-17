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
            throwingPaths: ["/calendar/2025-01-17"]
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
        XCTAssertEqual(networkService.requestedPaths, ["/calendar/2025-01-17"])
    }
}

private actor FakeTraineeDomainCacheStore: TraineeDomainCacheStoring {
    private struct ActiveDateListKey: Hashable {
        let namespace: String
        let startDate: String
        let endDate: String
    }

    private struct ActiveDateDetailKey: Hashable {
        let namespace: String
        let date: String
    }

    private struct DietRecordDetailKey: Hashable {
        let namespace: String
        let dietId: Int
    }

    private struct CachedValue<Value> {
        let value: Value
        let isFresh: Bool
    }

    private var activeDateLists: [ActiveDateListKey: CachedValue<[Date]>] = [:]
    private var activeDateDetails: [ActiveDateDetailKey: CachedValue<TraineeActiveDateDetailEntity>] = [:]
    private var dietRecordDetails: [DietRecordDetailKey: CachedValue<RecordListItemEntity>] = [:]
    private(set) var clearedNamespaces: [String] = []

    func loadActiveDateList(
        namespace: String,
        startDate: String,
        endDate: String,
        maxAge: TimeInterval?
    ) async throws -> [Date]? {
        let cached: CachedValue<[Date]>? = activeDateLists[
            .init(namespace: namespace, startDate: startDate, endDate: endDate)
        ]
        return cachedValue(cached, maxAge: maxAge)
    }

    func saveActiveDateList(
        _ dates: [Date],
        namespace: String,
        startDate: String,
        endDate: String
    ) async throws {
        activeDateLists[
            .init(namespace: namespace, startDate: startDate, endDate: endDate)
        ] = .init(value: dates, isFresh: true)
    }

    func loadActiveDateDetail(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> TraineeActiveDateDetailEntity? {
        let cached: CachedValue<TraineeActiveDateDetailEntity>? = activeDateDetails[
            .init(namespace: namespace, date: date)
        ]
        return cachedValue(cached, maxAge: maxAge)
    }

    func saveActiveDateDetail(
        _ entity: TraineeActiveDateDetailEntity,
        namespace: String,
        date: String
    ) async throws {
        activeDateDetails[
            .init(namespace: namespace, date: date)
        ] = .init(value: entity, isFresh: true)
    }

    func loadDietRecordDetail(
        namespace: String,
        dietId: Int,
        maxAge: TimeInterval?
    ) async throws -> RecordListItemEntity? {
        let cached: CachedValue<RecordListItemEntity>? = dietRecordDetails[
            .init(namespace: namespace, dietId: dietId)
        ]
        return cachedValue(cached, maxAge: maxAge)
    }

    func saveDietRecordDetail(
        _ entity: RecordListItemEntity,
        namespace: String,
        dietId: Int
    ) async throws {
        dietRecordDetails[
            .init(namespace: namespace, dietId: dietId)
        ] = .init(value: entity, isFresh: true)
    }

    func clear(namespace: String) async throws {
        clearedNamespaces.append(namespace)
        activeDateLists = activeDateLists.filter { $0.key.namespace != namespace }
        activeDateDetails = activeDateDetails.filter { $0.key.namespace != namespace }
        dietRecordDetails = dietRecordDetails.filter { $0.key.namespace != namespace }
    }

    func setActiveDateList(
        _ dates: [Date],
        namespace: String,
        startDate: String,
        endDate: String,
        isFresh: Bool
    ) {
        activeDateLists[
            .init(namespace: namespace, startDate: startDate, endDate: endDate)
        ] = .init(value: dates, isFresh: isFresh)
    }

    func setActiveDateDetail(
        _ entity: TraineeActiveDateDetailEntity,
        namespace: String,
        date: String,
        isFresh: Bool
    ) {
        activeDateDetails[
            .init(namespace: namespace, date: date)
        ] = .init(value: entity, isFresh: isFresh)
    }

    func activeDateList(
        namespace: String,
        startDate: String,
        endDate: String
    ) -> [Date]? {
        activeDateLists[
            .init(namespace: namespace, startDate: startDate, endDate: endDate)
        ]?.value
    }

    func activeDateDetail(
        namespace: String,
        date: String
    ) -> TraineeActiveDateDetailEntity? {
        activeDateDetails[
            .init(namespace: namespace, date: date)
        ]?.value
    }

    func setDietRecordDetail(
        _ entity: RecordListItemEntity,
        namespace: String,
        dietId: Int,
        isFresh: Bool
    ) {
        dietRecordDetails[
            .init(namespace: namespace, dietId: dietId)
        ] = .init(value: entity, isFresh: isFresh)
    }

    private func cachedValue<Value>(
        _ cached: CachedValue<Value>?,
        maxAge: TimeInterval?
    ) -> Value? {
        guard let cached else { return nil }
        guard maxAge == nil || cached.isFresh else { return nil }
        return cached.value
    }
}
