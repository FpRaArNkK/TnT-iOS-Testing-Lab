//
//  TraineeDomainCacheStore.swift
//  Data
//
//  Created by 박민서 on 2/17/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

protocol TraineeDomainCacheStoring: Sendable {
    func loadActiveDateList(
        namespace: String,
        startDate: String,
        endDate: String,
        maxAge: TimeInterval?
    ) async throws -> [Date]?
    func saveActiveDateList(_ dates: [Date], namespace: String, startDate: String, endDate: String) async throws

    func loadActiveDateDetail(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> TraineeActiveDateDetailEntity?
    func saveActiveDateDetail(_ entity: TraineeActiveDateDetailEntity, namespace: String, date: String) async throws

    func loadDietRecordDetail(
        namespace: String,
        dietId: Int,
        maxAge: TimeInterval?
    ) async throws -> RecordListItemEntity?
    func saveDietRecordDetail(_ entity: RecordListItemEntity, namespace: String, dietId: Int) async throws

    func clear(namespace: String) async throws
}

actor TraineeDomainCacheStore: TraineeDomainCacheStoring {
    static let live: TraineeDomainCacheStore = .init()

    private let cacheEngine: DomainCacheEngine
    private let now: @Sendable () -> Date

    init(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil,
        maxEntryCount: Int = 64,
        maxSnapshotAge: TimeInterval = 60 * 60 * 24,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let resolvedBaseDirectory: URL = baseDirectory
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.cacheEngine = DomainCacheEngine(
            policy: .init(
                directoryName: "TraineeDomainCache",
                maxEntryCount: maxEntryCount,
                maxSnapshotAge: maxSnapshotAge
            ),
            storage: JSONFileDomainSnapshotStore(
                fileManager: fileManager,
                baseDirectory: resolvedBaseDirectory
            ),
            now: now
        )
        self.now = now
    }

    func loadActiveDateList(
        namespace: String,
        startDate: String,
        endDate: String,
        maxAge: TimeInterval?
    ) async throws -> [Date]? {
        let snapshot: CachedActiveDateListSnapshot? = try await loadSnapshot(
            key: .activeDateList(namespace: namespace, startDate: startDate, endDate: endDate),
            maxAge: maxAge
        )
        guard let snapshot else { return nil }

        var dates: [Date] = []
        for value in snapshot.dates {
            guard let date: Date = value.toDate(format: .yyyyMMdd) else { return nil }
            dates.append(date)
        }
        return dates
    }

    func saveActiveDateList(
        _ dates: [Date],
        namespace: String,
        startDate: String,
        endDate: String
    ) async throws {
        try await saveSnapshot(
            CachedActiveDateListSnapshot(
                savedAt: now(),
                dates: dates.map { $0.toString(format: .yyyyMMdd) }
            ),
            key: .activeDateList(namespace: namespace, startDate: startDate, endDate: endDate)
        )
    }

    func loadActiveDateDetail(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> TraineeActiveDateDetailEntity? {
        let snapshot: CachedActiveDateDetailSnapshot? = try await loadSnapshot(
            key: .activeDateDetail(namespace: namespace, date: date),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveActiveDateDetail(
        _ entity: TraineeActiveDateDetailEntity,
        namespace: String,
        date: String
    ) async throws {
        try await saveSnapshot(
            CachedActiveDateDetailSnapshot(savedAt: now(), entity: entity),
            key: .activeDateDetail(namespace: namespace, date: date)
        )
    }

    func loadDietRecordDetail(
        namespace: String,
        dietId: Int,
        maxAge: TimeInterval?
    ) async throws -> RecordListItemEntity? {
        let snapshot: CachedRecordListItemSnapshot? = try await loadSnapshot(
            key: .dietRecordDetail(namespace: namespace, dietId: dietId),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveDietRecordDetail(
        _ entity: RecordListItemEntity,
        namespace: String,
        dietId: Int
    ) async throws {
        try await saveSnapshot(
            CachedRecordListItemSnapshot(savedAt: now(), entity: entity),
            key: .dietRecordDetail(namespace: namespace, dietId: dietId)
        )
    }

    func clear(namespace: String) async throws {
        try await cacheEngine.clear(namespace: namespace)
    }

    func performMaintenance() async throws {
        try await cacheEngine.cleanupSnapshotsAcrossNamespaces()
    }
}

private extension TraineeDomainCacheStore {
    func loadSnapshot<T: CacheSnapshot>(
        key: TraineeDomainCacheKey,
        maxAge: TimeInterval?
    ) async throws -> T? {
        let result: DomainCacheReadResult<T> = try await cacheEngine.loadSnapshot(
            T.self,
            key: key.domainCacheKey,
            maxAge: maxAge
        )
        return result.freshSnapshot
    }

    func saveSnapshot<T: CacheSnapshot>(
        _ snapshot: T,
        key: TraineeDomainCacheKey
    ) async throws {
        try await cacheEngine.saveSnapshot(snapshot, key: key.domainCacheKey)
    }
}

private enum TraineeDomainCacheKey {
    case activeDateList(namespace: String, startDate: String, endDate: String)
    case activeDateDetail(namespace: String, date: String)
    case dietRecordDetail(namespace: String, dietId: Int)

    var domainCacheKey: DomainCacheKey {
        switch self {
        case .activeDateList(let namespace, let startDate, let endDate):
            return .init(
                namespace: namespace,
                components: [
                    "active-date-list",
                    DomainCacheKey.safeComponent(startDate),
                    DomainCacheKey.safeComponent(endDate)
                ]
            )

        case .activeDateDetail(let namespace, let date):
            return .init(
                namespace: namespace,
                components: [
                    "active-date-detail",
                    DomainCacheKey.safeComponent(date)
                ]
            )

        case .dietRecordDetail(let namespace, let dietId):
            return .init(
                namespace: namespace,
                components: [
                    "diet-record-detail",
                    String(dietId)
                ]
            )
        }
    }
}

private typealias CacheSnapshot = DomainCacheSnapshot

private struct CachedActiveDateListSnapshot: CacheSnapshot {
    let savedAt: Date
    let dates: [String]
}

private struct CachedActiveDateDetailSnapshot: CacheSnapshot {
    let savedAt: Date
    let date: String
    let sessionInfo: CachedWorkoutListItemSnapshot?
    let records: [CachedRecordListItemSnapshot]

    init(savedAt: Date, entity: TraineeActiveDateDetailEntity) {
        self.savedAt = savedAt
        date = entity.date
        sessionInfo = entity.sessionInfo.map(CachedWorkoutListItemSnapshot.init(entity:))
        records = entity.records.map { CachedRecordListItemSnapshot(savedAt: savedAt, entity: $0) }
    }

    func toEntity() -> TraineeActiveDateDetailEntity {
        .init(
            date: date,
            sessionInfo: sessionInfo?.toEntity(),
            records: records.map { $0.toEntity() }
        )
    }
}

private struct CachedWorkoutListItemSnapshot: Codable {
    let id: Int
    let currentCount: Int
    let startDate: Date?
    let endDate: Date?
    let trainerProfileImageUrl: String?
    let trainerName: String
    let hasRecord: Bool

    init(entity: WorkoutListItemEntity) {
        id = entity.id
        currentCount = entity.currentCount
        startDate = entity.startDate
        endDate = entity.endDate
        trainerProfileImageUrl = entity.trainerProfileImageUrl
        trainerName = entity.trainerName
        hasRecord = entity.hasRecord
    }

    func toEntity() -> WorkoutListItemEntity {
        .init(
            id: id,
            currentCount: currentCount,
            startDate: startDate,
            endDate: endDate,
            trainerProfileImageUrl: trainerProfileImageUrl,
            trainerName: trainerName,
            hasRecord: hasRecord
        )
    }
}

private struct CachedRecordListItemSnapshot: CacheSnapshot {
    let savedAt: Date
    let id: Int
    let type: CachedRecordType?
    let date: Date?
    let title: String
    let hasFeedBack: Bool
    let imageUrl: String?

    init(savedAt: Date, entity: RecordListItemEntity) {
        self.savedAt = savedAt
        id = entity.id
        type = entity.type.map(CachedRecordType.init(type:))
        date = entity.date
        title = entity.title
        hasFeedBack = entity.hasFeedBack
        imageUrl = entity.imageUrl
    }

    func toEntity() -> RecordListItemEntity {
        .init(
            id: id,
            type: type?.toEntity(),
            date: date,
            title: title,
            hasFeedBack: hasFeedBack,
            imageUrl: imageUrl
        )
    }
}

private enum CachedRecordType: Codable {
    case session(count: Int)
    case workout(type: CachedWorkoutType)
    case diet(type: DietType)

    private enum CodingKeys: String, CodingKey {
        case kind
        case count
        case workoutType
        case dietType
    }

    private enum Kind: String, Codable {
        case session
        case workout
        case diet
    }

    init(type: RecordType) {
        switch type {
        case .session(let count):
            self = .session(count: count)
        case .workout(let type):
            self = .workout(type: CachedWorkoutType(type: type))
        case .diet(let type):
            self = .diet(type: type)
        }
    }

    init(from decoder: Decoder) throws {
        let container: KeyedDecodingContainer<CodingKeys> = try decoder.container(keyedBy: CodingKeys.self)
        let kind: Kind = try container.decode(Kind.self, forKey: .kind)

        switch kind {
        case .session:
            self = .session(count: try container.decode(Int.self, forKey: .count))
        case .workout:
            self = .workout(type: try container.decode(CachedWorkoutType.self, forKey: .workoutType))
        case .diet:
            let rawValue: String = try container.decode(String.self, forKey: .dietType)
            guard let dietType: DietType = DietType(rawValue: rawValue) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .dietType,
                    in: container,
                    debugDescription: "Unknown DietType raw value: \(rawValue)"
                )
            }
            self = .diet(type: dietType)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container: KeyedEncodingContainer<CodingKeys> = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case .session(let count):
            try container.encode(Kind.session, forKey: .kind)
            try container.encode(count, forKey: .count)
        case .workout(let type):
            try container.encode(Kind.workout, forKey: .kind)
            try container.encode(type, forKey: .workoutType)
        case .diet(let type):
            try container.encode(Kind.diet, forKey: .kind)
            try container.encode(type.rawValue, forKey: .dietType)
        }
    }

    func toEntity() -> RecordType {
        switch self {
        case .session(let count):
            return .session(count: count)
        case .workout(let type):
            return .workout(type: type.toEntity())
        case .diet(let type):
            return .diet(type: type)
        }
    }
}

private enum CachedWorkoutType: String, Codable {
    case upperBody
    case lowerBody
    case back
    case shoulder
    case cardio

    init(type: WorkoutType) {
        switch type {
        case .upperBody:
            self = .upperBody
        case .lowerBody:
            self = .lowerBody
        case .back:
            self = .back
        case .shoulder:
            self = .shoulder
        case .cardio:
            self = .cardio
        }
    }

    func toEntity() -> WorkoutType {
        switch self {
        case .upperBody:
            return .upperBody
        case .lowerBody:
            return .lowerBody
        case .back:
            return .back
        case .shoulder:
            return .shoulder
        case .cardio:
            return .cardio
        }
    }
}
