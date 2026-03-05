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
    func loadMonthlyLessonList(namespace: String, year: Int, month: Int, maxAge: TimeInterval?) async throws -> [DailyLessonCountEntity]?
    func saveMonthlyLessonList(_ lessons: [DailyLessonCountEntity], namespace: String, year: Int, month: Int) async throws

    func loadDateSessionList(namespace: String, date: String, maxAge: TimeInterval?) async throws -> GetDateSessionListEntity?
    func saveDateSessionList(_ entity: GetDateSessionListEntity, namespace: String, date: String) async throws

    func loadActiveTraineesList(namespace: String, maxAge: TimeInterval?) async throws -> GetActiveTraineesListResEntity?
    func saveActiveTraineesList(_ entity: GetActiveTraineesListResEntity, namespace: String) async throws

    func loadConnectedTraineeInfo(
        namespace: String,
        trainerId: Int64,
        traineeId: Int64,
        maxAge: TimeInterval?
    ) async throws -> ConnectedTraineeInfoEntity?
    func saveConnectedTraineeInfo(_ entity: ConnectedTraineeInfoEntity, namespace: String, trainerId: Int64, traineeId: Int64) async throws

    func clear(namespace: String) async throws
}

actor TrainerDomainCacheStore: TrainerDomainCacheStoring {
    static let live: TrainerDomainCacheStore = .init()

    private let fileManager: FileManager
    private let baseDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let maxEntryCount: Int
    private let maxSnapshotAge: TimeInterval
    private let now: @Sendable () -> Date

    init(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil,
        maxEntryCount: Int = 64,
        maxSnapshotAge: TimeInterval = 60 * 60 * 24,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fileManager = fileManager
        self.baseDirectory = baseDirectory
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.maxEntryCount = maxEntryCount
        self.maxSnapshotAge = maxSnapshotAge
        self.now = now

        let encoder: JSONEncoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder: JSONDecoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func loadMonthlyLessonList(
        namespace: String,
        year: Int,
        month: Int,
        maxAge: TimeInterval?
    ) async throws -> [DailyLessonCountEntity]? {
        let snapshot: CachedMonthlyLessonListSnapshot? = try loadSnapshot(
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
        try saveSnapshot(
            CachedMonthlyLessonListSnapshot(savedAt: now(), lessons: lessons),
            key: .monthlyLessonList(namespace: namespace, year: year, month: month)
        )
    }

    func loadDateSessionList(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> GetDateSessionListEntity? {
        let snapshot: CachedDateSessionListSnapshot? = try loadSnapshot(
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
        try saveSnapshot(
            CachedDateSessionListSnapshot(savedAt: now(), entity: entity),
            key: .dateSessionList(namespace: namespace, date: date)
        )
    }

    func loadActiveTraineesList(
        namespace: String,
        maxAge: TimeInterval?
    ) async throws -> GetActiveTraineesListResEntity? {
        let snapshot: CachedActiveTraineesListSnapshot? = try loadSnapshot(
            key: .activeTraineesList(namespace: namespace),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveActiveTraineesList(
        _ entity: GetActiveTraineesListResEntity,
        namespace: String
    ) async throws {
        try saveSnapshot(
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
        let snapshot: CachedConnectedTraineeInfoSnapshot? = try loadSnapshot(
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
        try saveSnapshot(
            CachedConnectedTraineeInfoSnapshot(savedAt: now(), entity: entity),
            key: .connectedTraineeInfo(namespace: namespace, trainerId: trainerId, traineeId: traineeId)
        )
    }

    func clear(namespace: String) async throws {
        let directory: URL = cacheDirectory
        guard fileManager.fileExists(atPath: directory.path) else { return }

        let fileURLs: [URL] = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        let prefix: String = "\(safeComponent(namespace))__"

        for fileURL in fileURLs where fileURL.lastPathComponent.hasPrefix(prefix) {
            try fileManager.removeItem(at: fileURL)
        }
    }
}

private extension TrainerDomainCacheStore {
    var cacheDirectory: URL {
        baseDirectory
            .appendingPathComponent("TrainerDomainCache", isDirectory: true)
    }

    func loadSnapshot<T: TrainerCacheSnapshot>(
        key: TrainerDomainCacheKey,
        maxAge: TimeInterval?
    ) throws -> T? {
        let fileURL: URL = fileURL(for: key)
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }

        let data: Data = try Data(contentsOf: fileURL)
        let snapshot: T = try decoder.decode(T.self, from: data)
        guard snapshot.isFresh(maxAge: maxAge, now: now()) else { return nil }
        return snapshot
    }

    func saveSnapshot<T: TrainerCacheSnapshot>(
        _ snapshot: T,
        key: TrainerDomainCacheKey
    ) throws {
        try fileManager.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )

        let data: Data = try encoder.encode(snapshot)
        try data.write(to: fileURL(for: key), options: .atomic)
        try cleanup(namespace: key.namespace)
    }

    func fileURL(for key: TrainerDomainCacheKey) -> URL {
        cacheDirectory.appendingPathComponent(key.fileName)
    }

    func cleanup(namespace: String) throws {
        let directory: URL = cacheDirectory
        guard fileManager.fileExists(atPath: directory.path) else { return }

        let prefix: String = "\(safeComponent(namespace))__"
        let fileURLs: [URL] = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )

        var candidates: [(url: URL, savedAt: Date)] = []
        for fileURL in fileURLs where fileURL.lastPathComponent.hasPrefix(prefix) {
            guard let data: Data = try? Data(contentsOf: fileURL),
                  let metadata: CachedSnapshotMetadata = try? decoder.decode(CachedSnapshotMetadata.self, from: data) else {
                try fileManager.removeItem(at: fileURL)
                continue
            }

            guard now().timeIntervalSince(metadata.savedAt) <= maxSnapshotAge else {
                try fileManager.removeItem(at: fileURL)
                continue
            }

            candidates.append((fileURL, metadata.savedAt))
        }

        let allowedEntryCount: Int = max(0, maxEntryCount)
        guard candidates.count > allowedEntryCount else { return }

        let expiredByCapacity: [(url: URL, savedAt: Date)] = Array(candidates
            .sorted { $0.savedAt < $1.savedAt }
            .prefix(candidates.count - allowedEntryCount))

        for candidate in expiredByCapacity {
            try fileManager.removeItem(at: candidate.url)
        }
    }
}

private enum TrainerDomainCacheKey {
    case monthlyLessonList(namespace: String, year: Int, month: Int)
    case dateSessionList(namespace: String, date: String)
    case activeTraineesList(namespace: String)
    case connectedTraineeInfo(namespace: String, trainerId: Int64, traineeId: Int64)

    var namespace: String {
        switch self {
        case .monthlyLessonList(let namespace, _, _),
             .dateSessionList(let namespace, _),
             .activeTraineesList(let namespace),
             .connectedTraineeInfo(let namespace, _, _):
            return namespace
        }
    }

    var fileName: String {
        switch self {
        case .monthlyLessonList(let namespace, let year, let month):
            return [
                safeComponent(namespace),
                "monthly-lesson-list",
                String(year),
                String(month)
            ].joined(separator: "__") + ".json"

        case .dateSessionList(let namespace, let date):
            return [
                safeComponent(namespace),
                "date-session-list",
                safeComponent(date)
            ].joined(separator: "__") + ".json"

        case .activeTraineesList(let namespace):
            return [
                safeComponent(namespace),
                "active-trainees-list"
            ].joined(separator: "__") + ".json"

        case .connectedTraineeInfo(let namespace, let trainerId, let traineeId):
            return [
                safeComponent(namespace),
                "connected-trainee-info",
                String(trainerId),
                String(traineeId)
            ].joined(separator: "__") + ".json"
        }
    }
}

private func safeComponent(_ value: String) -> String {
    Data(value.utf8)
        .base64EncodedString()
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "=", with: "")
}

private protocol TrainerCacheSnapshot: Codable {
    var savedAt: Date { get }
}

private extension TrainerCacheSnapshot {
    func isFresh(maxAge: TimeInterval?, now: Date) -> Bool {
        guard let maxAge else { return true }
        return now.timeIntervalSince(savedAt) <= maxAge
    }
}

private struct CachedSnapshotMetadata: Decodable {
    let savedAt: Date
}

private struct CachedMonthlyLessonListSnapshot: TrainerCacheSnapshot {
    let savedAt: Date
    let lessons: [CachedDailyLessonCountSnapshot]

    init(savedAt: Date, lessons: [DailyLessonCountEntity]) {
        self.savedAt = savedAt
        self.lessons = lessons.map(CachedDailyLessonCountSnapshot.init(entity:))
    }

    func toEntity() -> [DailyLessonCountEntity] {
        lessons.compactMap { $0.toEntity() }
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
