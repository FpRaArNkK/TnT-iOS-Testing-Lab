//
//  TraineeRepositoryCacheTestDoubles.swift
//  DataTests
//
//  Created by 박민서 on 3/8/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
@testable import Data
@testable import Domain

actor FakeTraineeDomainCacheStore: TraineeDomainCacheStoring {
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
        let age: TimeInterval
    }

    private var activeDateLists: [ActiveDateListKey: CachedValue<[Date]>] = [:]
    private var activeDateDetails: [ActiveDateDetailKey: CachedValue<TraineeActiveDateDetailEntity>] = [:]
    private var dietRecordDetails: [DietRecordDetailKey: CachedValue<RecordListItemEntity>] = [:]
    private(set) var clearedNamespaces: [String] = []
    private var activeDateDetailMaxAges: [TimeInterval?] = []
    private var clearError: Error?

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
        ] = .init(value: dates, age: 0)
    }

    func loadActiveDateDetail(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> TraineeActiveDateDetailEntity? {
        activeDateDetailMaxAges.append(maxAge)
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
        ] = .init(value: entity, age: 0)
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
        ] = .init(value: entity, age: 0)
    }

    func clear(namespace: String) async throws {
        clearedNamespaces.append(namespace)
        if let clearError {
            throw clearError
        }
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
        ] = .init(value: dates, age: isFresh ? 0 : 60 * 10)
    }

    func setActiveDateDetail(
        _ entity: TraineeActiveDateDetailEntity,
        namespace: String,
        date: String,
        isFresh: Bool
    ) {
        setActiveDateDetail(entity, namespace: namespace, date: date, age: isFresh ? 0 : 60 * 10)
    }

    func setActiveDateDetail(
        _ entity: TraineeActiveDateDetailEntity,
        namespace: String,
        date: String,
        age: TimeInterval
    ) {
        activeDateDetails[
            .init(namespace: namespace, date: date)
        ] = .init(value: entity, age: age)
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
        ] = .init(value: entity, age: isFresh ? 0 : 60 * 10)
    }

    func dietRecordDetail(
        namespace: String,
        dietId: Int
    ) -> RecordListItemEntity? {
        dietRecordDetails[
            .init(namespace: namespace, dietId: dietId)
        ]?.value
    }

    func activeDateDetailMaxAgeCalls() -> [TimeInterval?] {
        activeDateDetailMaxAges
    }

    func setClearError(_ error: Error) {
        clearError = error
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

final class TraineeCacheDateProvider: @unchecked Sendable {
    var current: Date

    init(_ current: Date) {
        self.current = current
    }

    func now() -> Date {
        current
    }
}
