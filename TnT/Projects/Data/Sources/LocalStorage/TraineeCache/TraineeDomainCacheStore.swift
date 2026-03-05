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
    func loadActiveDateList(namespace: String, startDate: String, endDate: String, maxAge: TimeInterval?) async throws -> [Date]?
    func saveActiveDateList(_ dates: [Date], namespace: String, startDate: String, endDate: String) async throws

    func loadActiveDateDetail(namespace: String, date: String, maxAge: TimeInterval?) async throws -> TraineeActiveDateDetailEntity?
    func saveActiveDateDetail(_ entity: TraineeActiveDateDetailEntity, namespace: String, date: String) async throws

    func loadDietRecordDetail(namespace: String, dietId: Int, maxAge: TimeInterval?) async throws -> RecordListItemEntity?
    func saveDietRecordDetail(_ entity: RecordListItemEntity, namespace: String, dietId: Int) async throws

    func clear(namespace: String) async throws
}

actor TraineeDomainCacheStore: TraineeDomainCacheStoring {
    static let live: TraineeDomainCacheStore = .init()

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

    func loadActiveDateList(
        namespace: String,
        startDate: String,
        endDate: String,
        maxAge: TimeInterval?
    ) async throws -> [Date]? {
        let snapshot: CachedActiveDateListSnapshot? = try loadSnapshot(
            key: .activeDateList(namespace: namespace, startDate: startDate, endDate: endDate),
            maxAge: maxAge
        )
        return snapshot?.dates
            .compactMap { $0.toDate(format: .yyyyMMdd) }
    }

    func saveActiveDateList(
        _ dates: [Date],
        namespace: String,
        startDate: String,
        endDate: String
    ) async throws {
        try saveSnapshot(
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
        let snapshot: CachedActiveDateDetailSnapshot? = try loadSnapshot(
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
        try saveSnapshot(
            CachedActiveDateDetailSnapshot(savedAt: now(), entity: entity),
            key: .activeDateDetail(namespace: namespace, date: date)
        )
    }

    func loadDietRecordDetail(
        namespace: String,
        dietId: Int,
        maxAge: TimeInterval?
    ) async throws -> RecordListItemEntity? {
        let snapshot: CachedRecordListItemSnapshot? = try loadSnapshot(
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
        try saveSnapshot(
            CachedRecordListItemSnapshot(savedAt: now(), entity: entity),
            key: .dietRecordDetail(namespace: namespace, dietId: dietId)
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

private extension TraineeDomainCacheStore {
    var cacheDirectory: URL {
        baseDirectory
            .appendingPathComponent("TraineeDomainCache", isDirectory: true)
    }

    func loadSnapshot<T: CacheSnapshot>(
        key: TraineeDomainCacheKey,
        maxAge: TimeInterval?
    ) throws -> T? {
        let fileURL: URL = fileURL(for: key)
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }

        let data: Data = try Data(contentsOf: fileURL)
        let snapshot: T = try decoder.decode(T.self, from: data)
        guard snapshot.isFresh(maxAge: maxAge, now: now()) else { return nil }
        return snapshot
    }

    func saveSnapshot<T: CacheSnapshot>(
        _ snapshot: T,
        key: TraineeDomainCacheKey
    ) throws {
        try fileManager.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )

        let data: Data = try encoder.encode(snapshot)
        try data.write(to: fileURL(for: key), options: .atomic)
        try cleanup(namespace: key.namespace)
    }

    func fileURL(for key: TraineeDomainCacheKey) -> URL {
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

private enum TraineeDomainCacheKey {
    case activeDateList(namespace: String, startDate: String, endDate: String)
    case activeDateDetail(namespace: String, date: String)
    case dietRecordDetail(namespace: String, dietId: Int)

    var namespace: String {
        switch self {
        case .activeDateList(let namespace, _, _),
             .activeDateDetail(let namespace, _),
             .dietRecordDetail(let namespace, _):
            return namespace
        }
    }

    var fileName: String {
        switch self {
        case .activeDateList(let namespace, let startDate, let endDate):
            return [
                safeComponent(namespace),
                "active-date-list",
                safeComponent(startDate),
                safeComponent(endDate)
            ].joined(separator: "__") + ".json"

        case .activeDateDetail(let namespace, let date):
            return [
                safeComponent(namespace),
                "active-date-detail",
                safeComponent(date)
            ].joined(separator: "__") + ".json"

        case .dietRecordDetail(let namespace, let dietId):
            return [
                safeComponent(namespace),
                "diet-record-detail",
                String(dietId)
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

private protocol CacheSnapshot: Codable {
    var savedAt: Date { get }
}

private extension CacheSnapshot {
    func isFresh(maxAge: TimeInterval?, now: Date) -> Bool {
        guard let maxAge else { return true }
        return now.timeIntervalSince(savedAt) <= maxAge
    }
}

private struct CachedSnapshotMetadata: Decodable {
    let savedAt: Date
}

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
