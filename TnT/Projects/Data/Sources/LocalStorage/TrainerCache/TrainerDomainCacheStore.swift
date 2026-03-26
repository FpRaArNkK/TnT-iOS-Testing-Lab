//
//  TrainerDomainCacheStore.swift
//  Data
//
//  Created by 박민서 on 3/3/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

protocol TrainerDomainCacheStoring: Sendable {
    func loadMonthlyLessonList(
        namespace: String,
        year: Int,
        month: Int,
        maxAge: TimeInterval?
    ) async throws -> [DailyLessonCountEntity]?
    func saveMonthlyLessonList(
        _ lessons: [DailyLessonCountEntity],
        namespace: String,
        year: Int,
        month: Int
    ) async throws

    func loadDateSessionList(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> GetDateSessionListEntity?
    func saveDateSessionList(_ entity: GetDateSessionListEntity, namespace: String, date: String) async throws

    func loadActiveTraineesList(
        namespace: String,
        maxAge: TimeInterval?
    ) async throws -> GetActiveTraineesListResEntity?
    func saveActiveTraineesList(_ entity: GetActiveTraineesListResEntity, namespace: String) async throws

    func loadConnectedTraineeInfo(
        namespace: String,
        trainerId: Int64,
        traineeId: Int64,
        maxAge: TimeInterval?
    ) async throws -> ConnectedTraineeInfoEntity?
    func saveConnectedTraineeInfo(
        _ entity: ConnectedTraineeInfoEntity,
        namespace: String,
        trainerId: Int64,
        traineeId: Int64
    ) async throws

    func clear(namespace: String) async throws
}

actor TrainerDomainCacheStore: TrainerDomainCacheStoring {
    static let live: TrainerDomainCacheStore = .init()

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
                directoryName: "TrainerDomainCache",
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

    func loadMonthlyLessonList(
        namespace: String,
        year: Int,
        month: Int,
        maxAge: TimeInterval?
    ) async throws -> [DailyLessonCountEntity]? {
        let snapshot: CachedMonthlyLessonListSnapshot? = try await loadSnapshot(
            key: .monthlyLessonList(namespace: namespace, year: year, month: month),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveMonthlyLessonList(
        _ lessons: [DailyLessonCountEntity],
        namespace: String,
        year: Int,
        month: Int
    ) async throws {
        try await saveSnapshot(
            CachedMonthlyLessonListSnapshot(savedAt: now(), lessons: lessons),
            key: .monthlyLessonList(namespace: namespace, year: year, month: month)
        )
    }

    func loadDateSessionList(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> GetDateSessionListEntity? {
        let snapshot: CachedDateSessionListSnapshot? = try await loadSnapshot(
            key: .dateSessionList(namespace: namespace, date: date),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveDateSessionList(
        _ entity: GetDateSessionListEntity,
        namespace: String,
        date: String
    ) async throws {
        try await saveSnapshot(
            CachedDateSessionListSnapshot(savedAt: now(), entity: entity),
            key: .dateSessionList(namespace: namespace, date: date)
        )
    }

    func loadActiveTraineesList(
        namespace: String,
        maxAge: TimeInterval?
    ) async throws -> GetActiveTraineesListResEntity? {
        let snapshot: CachedActiveTraineesListSnapshot? = try await loadSnapshot(
            key: .activeTraineesList(namespace: namespace),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveActiveTraineesList(
        _ entity: GetActiveTraineesListResEntity,
        namespace: String
    ) async throws {
        try await saveSnapshot(
            CachedActiveTraineesListSnapshot(savedAt: now(), entity: entity),
            key: .activeTraineesList(namespace: namespace)
        )
    }

    func loadConnectedTraineeInfo(
        namespace: String,
        trainerId: Int64,
        traineeId: Int64,
        maxAge: TimeInterval?
    ) async throws -> ConnectedTraineeInfoEntity? {
        let snapshot: CachedConnectedTraineeInfoSnapshot? = try await loadSnapshot(
            key: .connectedTraineeInfo(namespace: namespace, trainerId: trainerId, traineeId: traineeId),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveConnectedTraineeInfo(
        _ entity: ConnectedTraineeInfoEntity,
        namespace: String,
        trainerId: Int64,
        traineeId: Int64
    ) async throws {
        try await saveSnapshot(
            CachedConnectedTraineeInfoSnapshot(savedAt: now(), entity: entity),
            key: .connectedTraineeInfo(namespace: namespace, trainerId: trainerId, traineeId: traineeId)
        )
    }

    func clear(namespace: String) async throws {
        try await cacheEngine.clear(namespace: namespace)
    }

    func performMaintenance() async throws {
        try await cacheEngine.cleanupSnapshotsAcrossNamespaces()
    }
}

private extension TrainerDomainCacheStore {
    func loadSnapshot<T: TrainerCacheSnapshot>(
        key: TrainerDomainCacheKey,
        maxAge: TimeInterval?
    ) async throws -> T? {
        let result: DomainCacheReadResult<T> = try await cacheEngine.loadSnapshot(
            T.self,
            key: key.domainCacheKey,
            maxAge: maxAge
        )
        return result.freshSnapshot
    }

    func saveSnapshot<T: TrainerCacheSnapshot>(
        _ snapshot: T,
        key: TrainerDomainCacheKey
    ) async throws {
        try await cacheEngine.saveSnapshot(snapshot, key: key.domainCacheKey)
    }
}

private enum TrainerDomainCacheKey {
    case monthlyLessonList(namespace: String, year: Int, month: Int)
    case dateSessionList(namespace: String, date: String)
    case activeTraineesList(namespace: String)
    case connectedTraineeInfo(namespace: String, trainerId: Int64, traineeId: Int64)

    var domainCacheKey: DomainCacheKey {
        switch self {
        case .monthlyLessonList(let namespace, let year, let month):
            return .init(
                namespace: namespace,
                components: [
                    "monthly-lesson-list",
                    String(year),
                    String(month)
                ]
            )

        case .dateSessionList(let namespace, let date):
            return .init(
                namespace: namespace,
                components: [
                    "date-session-list",
                    DomainCacheKey.safeComponent(date)
                ]
            )

        case .activeTraineesList(let namespace):
            return .init(
                namespace: namespace,
                components: ["active-trainees-list"]
            )

        case .connectedTraineeInfo(let namespace, let trainerId, let traineeId):
            return .init(
                namespace: namespace,
                components: [
                    "connected-trainee-info",
                    String(trainerId),
                    String(traineeId)
                ]
            )
        }
    }
}

private typealias TrainerCacheSnapshot = DomainCacheSnapshot

private struct CachedMonthlyLessonListSnapshot: TrainerCacheSnapshot {
    let savedAt: Date
    let lessons: [CachedDailyLessonCountSnapshot]

    init(savedAt: Date, lessons: [DailyLessonCountEntity]) {
        self.savedAt = savedAt
        self.lessons = lessons.map(CachedDailyLessonCountSnapshot.init(entity:))
    }

    func toEntity() -> [DailyLessonCountEntity]? {
        var entities: [DailyLessonCountEntity] = []
        for lesson in lessons {
            guard let entity: DailyLessonCountEntity = lesson.toEntity() else { return nil }
            entities.append(entity)
        }
        return entities
    }
}

private struct CachedDailyLessonCountSnapshot: Codable {
    let date: String
    let count: Int

    init(entity: DailyLessonCountEntity) {
        date = entity.date.toString(format: .yyyyMMdd)
        count = entity.count
    }

    func toEntity() -> DailyLessonCountEntity? {
        guard let date: Date = date.toDate(format: .yyyyMMdd) else { return nil }
        return .init(date: date, count: count)
    }
}

private struct CachedDateSessionListSnapshot: TrainerCacheSnapshot {
    let savedAt: Date
    let count: Int
    let date: String
    let lessons: [CachedSessionSnapshot]

    init(savedAt: Date, entity: GetDateSessionListEntity) {
        self.savedAt = savedAt
        count = entity.count
        date = entity.date
        lessons = entity.lessons.map(CachedSessionSnapshot.init(entity:))
    }

    func toEntity() -> GetDateSessionListEntity {
        .init(
            count: count,
            date: date,
            lessons: lessons.map { $0.toEntity() }
        )
    }
}

private struct CachedSessionSnapshot: Codable {
    let ptLessonId: String
    let traineeId: String
    let traineeName: String
    let traineeProfileImageUrl: String
    let session: Int
    let startTime: String
    let endTime: String
    let isCompleted: Bool

    init(entity: SessonEntity) {
        ptLessonId = entity.ptLessonId
        traineeId = entity.traineeId
        traineeName = entity.traineeName
        traineeProfileImageUrl = entity.traineeProfileImageUrl
        session = entity.session
        startTime = entity.startTime
        endTime = entity.endTime
        isCompleted = entity.isCompleted
    }

    func toEntity() -> SessonEntity {
        .init(
            ptLessonId: ptLessonId,
            traineeId: traineeId,
            traineeName: traineeName,
            traineeProfileImageUrl: traineeProfileImageUrl,
            session: session,
            startTime: startTime,
            endTime: endTime,
            isCompleted: isCompleted
        )
    }
}

private struct CachedActiveTraineesListSnapshot: TrainerCacheSnapshot {
    let savedAt: Date
    let trainees: [CachedActiveTraineeInfoSnapshot]

    init(savedAt: Date, entity: GetActiveTraineesListResEntity) {
        self.savedAt = savedAt
        trainees = entity.trainees.map(CachedActiveTraineeInfoSnapshot.init(entity:))
    }

    func toEntity() -> GetActiveTraineesListResEntity {
        .init(trainees: trainees.map { $0.toEntity() })
    }
}

private struct CachedActiveTraineeInfoSnapshot: Codable {
    let id: Int
    let name: String
    let profileImageUrl: String
    let finishedPtCount: Int
    let totalPtCount: Int
    let memo: String
    let ptGoals: [String]

    init(entity: ActiveTraineeInfoResEntity) {
        id = entity.id
        name = entity.name
        profileImageUrl = entity.profileImageUrl
        finishedPtCount = entity.finishedPtCount
        totalPtCount = entity.totalPtCount
        memo = entity.memo
        ptGoals = entity.ptGoals
    }

    func toEntity() -> ActiveTraineeInfoResEntity {
        .init(
            id: id,
            name: name,
            profileImageUrl: profileImageUrl,
            finishedPtCount: finishedPtCount,
            totalPtCount: totalPtCount,
            memo: memo,
            ptGoals: ptGoals
        )
    }
}

private struct CachedConnectedTraineeInfoSnapshot: TrainerCacheSnapshot {
    let savedAt: Date
    let connectionInfo: CachedConnectionInfoSnapshot
    let traineeProfile: CachedConnectedTraineeProfileSnapshot

    init(savedAt: Date, entity: ConnectedTraineeInfoEntity) {
        self.savedAt = savedAt
        connectionInfo = .init(entity: entity.connectionInfo)
        traineeProfile = .init(entity: entity.traineeProfile)
    }

    func toEntity() -> ConnectedTraineeInfoEntity {
        .init(
            connectionInfo: connectionInfo.toEntity(),
            traineeProfile: traineeProfile.toEntity()
        )
    }
}

private struct CachedConnectionInfoSnapshot: Codable {
    let trainerName: String
    let traineeName: String
    let trainerProfileImageUrl: String
    let traineeProfileImageUrl: String

    init(entity: ConnectionInfoEntity) {
        trainerName = entity.trainerName
        traineeName = entity.traineeName
        trainerProfileImageUrl = entity.trainerProfileImageUrl?.absoluteString ?? ""
        traineeProfileImageUrl = entity.traineeProfileImageUrl?.absoluteString ?? ""
    }

    func toEntity() -> ConnectionInfoEntity {
        .init(
            trainerName: trainerName,
            traineeName: traineeName,
            trainerProfileImageUrl: trainerProfileImageUrl,
            traineeProfileImageUrl: traineeProfileImageUrl
        )
    }
}

private struct CachedConnectedTraineeProfileSnapshot: Codable {
    let traineeName: String
    let imageUrl: String
    let age: Int?
    let height: Double?
    let weight: Double?
    let ptGoal: String
    let cautionNote: String?

    init(entity: ConnectedTraineeProfileEntity) {
        traineeName = entity.traineeName
        imageUrl = entity.imageUrl
        age = entity.age
        height = entity.height
        weight = entity.weight
        ptGoal = entity.ptGoal
        cautionNote = entity.cautionNote
    }

    func toEntity() -> ConnectedTraineeProfileEntity {
        .init(
            traineeName: traineeName,
            imageUrl: imageUrl,
            age: age,
            height: height,
            weight: weight,
            ptGoal: ptGoal,
            cautionNote: cautionNote
        )
    }
}
