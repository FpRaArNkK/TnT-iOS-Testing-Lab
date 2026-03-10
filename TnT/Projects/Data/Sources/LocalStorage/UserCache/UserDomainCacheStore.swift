//
//  UserDomainCacheStore.swift
//  Data
//
//  Created by 박민서 on 3/10/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

protocol UserDomainCacheStoring: Sendable {
    func loadMyPageInfo(namespace: String, maxAge: TimeInterval?) async throws -> UserMyPageEntity?
    func saveMyPageInfo(_ entity: UserMyPageEntity, namespace: String) async throws
    func clear(namespace: String) async throws
}

actor UserDomainCacheStore: UserDomainCacheStoring {
    static let live: UserDomainCacheStore = .init()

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
        maxEntryCount: Int = 8,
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

    func loadMyPageInfo(
        namespace: String,
        maxAge: TimeInterval?
    ) async throws -> UserMyPageEntity? {
        let snapshot: CachedUserMyPageSnapshot? = try loadSnapshot(
            key: .myPageInfo(namespace: namespace),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveMyPageInfo(
        _ entity: UserMyPageEntity,
        namespace: String
    ) async throws {
        try saveSnapshot(
            CachedUserMyPageSnapshot(savedAt: now(), entity: entity),
            key: .myPageInfo(namespace: namespace)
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

private extension UserDomainCacheStore {
    var cacheDirectory: URL {
        baseDirectory
            .appendingPathComponent("UserDomainCache", isDirectory: true)
    }

    func loadSnapshot<T: UserCacheSnapshot>(
        key: UserDomainCacheKey,
        maxAge: TimeInterval?
    ) throws -> T? {
        let fileURL: URL = fileURL(for: key)
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }

        let data: Data = try Data(contentsOf: fileURL)
        let snapshot: T = try decoder.decode(T.self, from: data)
        guard snapshot.isFresh(maxAge: maxAge, now: now()) else { return nil }
        return snapshot
    }

    func saveSnapshot<T: UserCacheSnapshot>(
        _ snapshot: T,
        key: UserDomainCacheKey
    ) throws {
        try fileManager.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )

        let data: Data = try encoder.encode(snapshot)
        try data.write(to: fileURL(for: key), options: .atomic)
        try cleanup(namespace: key.namespace)
    }

    func fileURL(for key: UserDomainCacheKey) -> URL {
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
                  let metadata: CachedUserSnapshotMetadata = try? decoder.decode(CachedUserSnapshotMetadata.self, from: data) else {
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

private enum UserDomainCacheKey {
    case myPageInfo(namespace: String)

    var namespace: String {
        switch self {
        case .myPageInfo(let namespace):
            return namespace
        }
    }

    var fileName: String {
        switch self {
        case .myPageInfo(let namespace):
            return [
                safeComponent(namespace),
                "my-page-info"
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

private protocol UserCacheSnapshot: Codable {
    var savedAt: Date { get }
}

private extension UserCacheSnapshot {
    func isFresh(maxAge: TimeInterval?, now: Date) -> Bool {
        guard let maxAge else { return true }
        return now.timeIntervalSince(savedAt) <= maxAge
    }
}

private struct CachedUserSnapshotMetadata: Decodable {
    let savedAt: Date
}

private struct CachedUserMyPageSnapshot: UserCacheSnapshot {
    let savedAt: Date
    let name: String
    let email: String
    let profileImageUrl: String
    let memberType: CachedSessionMemberType
    let socialType: String
    let trainer: CachedUserMyPageTrainerInfo?
    let trainee: CachedUserMyPageTraineeInfo?

    init(savedAt: Date, entity: UserMyPageEntity) {
        self.savedAt = savedAt
        name = entity.name
        email = entity.email
        profileImageUrl = entity.profileImageUrl
        memberType = CachedSessionMemberType(memberType: entity.memberType)
        socialType = entity.socialType
        trainer = entity.trainer.map(CachedUserMyPageTrainerInfo.init(entity:))
        trainee = entity.trainee.map(CachedUserMyPageTraineeInfo.init(entity:))
    }

    func toEntity() -> UserMyPageEntity {
        .init(
            name: name,
            email: email,
            profileImageUrl: profileImageUrl,
            memberType: memberType.toEntity(),
            socialType: socialType,
            trainer: trainer?.toEntity(),
            trainee: trainee?.toEntity()
        )
    }
}

private struct CachedUserMyPageTrainerInfo: Codable {
    let activeTraineeCount: Int?
    let totalTraineeCount: Int?

    init(entity: UserMyPageTrainerInfoEntity) {
        activeTraineeCount = entity.activeTraineeCount
        totalTraineeCount = entity.totalTraineeCount
    }

    func toEntity() -> UserMyPageTrainerInfoEntity {
        .init(
            activeTraineeCount: activeTraineeCount,
            totalTraineeCount: totalTraineeCount
        )
    }
}

private struct CachedUserMyPageTraineeInfo: Codable {
    let isConnected: Bool
    let birthday: String?
    let age: Int?
    let height: Double?
    let weight: Double?
    let cautionNote: String?
    let ptGoals: [String]

    init(entity: UserMyPageTraineeInfoEntity) {
        isConnected = entity.isConnected
        birthday = entity.birthday
        age = entity.age
        height = entity.height
        weight = entity.weight
        cautionNote = entity.cautionNote
        ptGoals = entity.ptGoals
    }

    func toEntity() -> UserMyPageTraineeInfoEntity {
        .init(
            isConnected: isConnected,
            birthday: birthday,
            age: age,
            height: height,
            weight: weight,
            cautionNote: cautionNote,
            ptGoals: ptGoals
        )
    }
}

private enum CachedSessionMemberType: String, Codable {
    case trainer
    case trainee
    case unregistered
    case unknown

    init(memberType: SessionMemberType) {
        switch memberType {
        case .trainer:
            self = .trainer
        case .trainee:
            self = .trainee
        case .unregistered:
            self = .unregistered
        case .unknown:
            self = .unknown
        }
    }

    func toEntity() -> SessionMemberType {
        switch self {
        case .trainer:
            return .trainer
        case .trainee:
            return .trainee
        case .unregistered:
            return .unregistered
        case .unknown:
            return .unknown
        }
    }
}
