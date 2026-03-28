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

    private let cacheEngine: DomainCacheEngine
    private let now: @Sendable () -> Date

    init(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil,
        maxEntryCount: Int = 8,
        maxSnapshotAge: TimeInterval = 60 * 60 * 24,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let resolvedBaseDirectory: URL = baseDirectory
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.cacheEngine = DomainCacheEngine(
            policy: .init(
                directoryName: "UserDomainCache",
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

    func loadMyPageInfo(
        namespace: String,
        maxAge: TimeInterval?
    ) async throws -> UserMyPageEntity? {
        let snapshot: CachedUserMyPageSnapshot? = try await loadSnapshot(
            key: .myPageInfo(namespace: namespace),
            maxAge: maxAge
        )
        return snapshot?.toEntity()
    }

    func saveMyPageInfo(
        _ entity: UserMyPageEntity,
        namespace: String
    ) async throws {
        try await saveSnapshot(
            CachedUserMyPageSnapshot(savedAt: now(), entity: entity),
            key: .myPageInfo(namespace: namespace)
        )
    }

    func clear(namespace: String) async throws {
        try await cacheEngine.clear(namespace: namespace)
    }

    func performMaintenance() async throws {
        try await cacheEngine.cleanupSnapshotsAcrossNamespaces()
    }
}

private extension UserDomainCacheStore {
    func loadSnapshot<T: UserCacheSnapshot>(
        key: UserDomainCacheKey,
        maxAge: TimeInterval?
    ) async throws -> T? {
        let result: DomainCacheReadResult<T> = try await cacheEngine.loadSnapshot(
            T.self,
            key: key.domainCacheKey,
            maxAge: maxAge
        )
        return result.freshSnapshot
    }

    func saveSnapshot<T: UserCacheSnapshot>(
        _ snapshot: T,
        key: UserDomainCacheKey
    ) async throws {
        try await cacheEngine.saveSnapshot(snapshot, key: key.domainCacheKey)
    }
}

private enum UserDomainCacheKey {
    case myPageInfo(namespace: String)

    var domainCacheKey: DomainCacheKey {
        switch self {
        case .myPageInfo(let namespace):
            return .init(
                namespace: namespace,
                components: ["my-page-info"]
            )
        }
    }
}

private typealias UserCacheSnapshot = DomainCacheSnapshot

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
