//
//  DomainSnapshotStoreContractTests.swift
//  DataTests
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data

struct DomainSnapshotStoreContract {
    let makeStore: () throws -> any DomainSnapshotStoring
    let seedRawData: (Data, Date, DomainCacheKey, DomainCachePolicy) async throws -> Void
    let readRawData: (DomainCacheKey, DomainCachePolicy) async throws -> Data?

    func assertSaveLoadAndRemoveSnapshotsAreNamespaceScoped() async throws {
        let sut: any DomainSnapshotStoring = try makeStore()
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 8, maxSnapshotAge: 60 * 60)
        let savedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
        let keyA: DomainCacheKey = .init(namespace: "session-A", components: ["profile"])
        let keyB: DomainCacheKey = .init(namespace: "session-B", components: ["profile"])

        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: savedAt, value: "A"),
            key: keyA,
            policy: policy
        )
        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: savedAt, value: "B"),
            key: keyB,
            policy: policy
        )

        let savedRawData: Data? = try await readRawData(keyA, policy)
        let savedData: Data = try XCTUnwrap(savedRawData)
        let savedJSON: [String: Any] = try XCTUnwrap(JSONSerialization.jsonObject(with: savedData) as? [String: Any])
        XCTAssertNotNil(savedJSON["savedAt"])
        XCTAssertEqual(savedJSON["value"] as? String, "A")
        XCTAssertNil(savedJSON["snapshot"])

        let loadedA: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: keyA,
            policy: policy
        )
        XCTAssertEqual(loadedA?.snapshot.value, "A")

        try await sut.removeSnapshots(namespace: "session-A", policy: policy)

        let removedA: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: keyA,
            policy: policy
        )
        let retainedB: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: keyB,
            policy: policy
        )
        XCTAssertNil(removedA)
        XCTAssertEqual(retainedB?.snapshot.value, "B")
    }

    func assertCleanupDeletesMalformedExpiredAndCapacityOverflowSnapshots() async throws {
        let sut: any DomainSnapshotStoring = try makeStore()
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 1, maxSnapshotAge: 60)
        let now: Date = Date(timeIntervalSince1970: 1_700_000_000)
        let expiredKey: DomainCacheKey = .init(namespace: "session-A", components: ["expired"])
        let oldestKey: DomainCacheKey = .init(namespace: "session-A", components: ["oldest"])
        let newestKey: DomainCacheKey = .init(namespace: "session-A", components: ["newest"])
        let malformedKey: DomainCacheKey = .init(namespace: "session-A", components: ["malformed"])

        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now.addingTimeInterval(-120), value: "expired"),
            key: expiredKey,
            policy: policy
        )
        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now.addingTimeInterval(-2), value: "oldest"),
            key: oldestKey,
            policy: policy
        )
        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now.addingTimeInterval(-1), value: "newest"),
            key: newestKey,
            policy: policy
        )
        try await seedRawData(Data("broken".utf8), now, malformedKey, policy)

        try await sut.cleanupSnapshots(namespace: "session-A", policy: policy, now: now)

        let expired: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: expiredKey,
            policy: policy
        )
        let oldest: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: oldestKey,
            policy: policy
        )
        let newest: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: newestKey,
            policy: policy
        )

        XCTAssertNil(expired)
        XCTAssertNil(oldest)
        let malformedData: Data? = try await readRawData(malformedKey, policy)
        XCTAssertNil(malformedData)
        XCTAssertEqual(newest?.snapshot.value, "newest")
    }

    func assertCleanupDeletesExpiredSnapshotsFromOtherNamespaces() async throws {
        let sut: any DomainSnapshotStoring = try makeStore()
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 8, maxSnapshotAge: 60)
        let now: Date = Date(timeIntervalSince1970: 1_700_000_000)
        let expiredKey: DomainCacheKey = .init(namespace: "retired-session", components: ["profile"])
        let currentKey: DomainCacheKey = .init(namespace: "current-session", components: ["profile"])

        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now.addingTimeInterval(-120), value: "expired"),
            key: expiredKey,
            policy: policy
        )
        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now, value: "current"),
            key: currentKey,
            policy: policy
        )

        try await sut.cleanupSnapshots(namespace: "current-session", policy: policy, now: now)

        let expired: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: expiredKey,
            policy: policy
        )
        let current: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: currentKey,
            policy: policy
        )

        XCTAssertNil(expired)
        XCTAssertEqual(current?.snapshot.value, "current")
    }

    func assertGlobalCleanupDeletesExpiredAndMalformedSnapshotsWithoutCapacityEviction() async throws {
        let sut: any DomainSnapshotStoring = try makeStore()
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 1, maxSnapshotAge: 60)
        let now: Date = Date(timeIntervalSince1970: 1_700_000_000)
        let expiredKey: DomainCacheKey = .init(namespace: "retired-session", components: ["expired"])
        let freshKeyA: DomainCacheKey = .init(namespace: "session-A", components: ["fresh"])
        let freshKeyB: DomainCacheKey = .init(namespace: "session-B", components: ["fresh"])
        let malformedKey: DomainCacheKey = .init(namespace: "retired-session", components: ["malformed"])

        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now.addingTimeInterval(-120), value: "expired"),
            key: expiredKey,
            policy: policy
        )
        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now, value: "A"),
            key: freshKeyA,
            policy: policy
        )
        try await sut.saveSnapshot(
            ContractSnapshot(savedAt: now, value: "B"),
            key: freshKeyB,
            policy: policy
        )
        try await seedRawData(Data("broken".utf8), now, malformedKey, policy)

        try await sut.cleanupSnapshots(policy: policy, now: now)

        let expired: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: expiredKey,
            policy: policy
        )
        let freshA: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: freshKeyA,
            policy: policy
        )
        let freshB: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: freshKeyB,
            policy: policy
        )

        XCTAssertNil(expired)
        let malformedData: Data? = try await readRawData(malformedKey, policy)
        XCTAssertNil(malformedData)
        XCTAssertEqual(freshA?.snapshot.value, "A")
        XCTAssertEqual(freshB?.snapshot.value, "B")
    }

    func assertLoadSnapshotSupportsEnvelopeData() async throws {
        let sut: any DomainSnapshotStoring = try makeStore()
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 8, maxSnapshotAge: 60 * 60)
        let key: DomainCacheKey = .init(namespace: "session-A", components: ["profile"])
        let savedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
        let encoder: JSONEncoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let envelope: DomainCacheEnvelope<ContractSnapshot> = DomainCacheEnvelope(
            snapshot: ContractSnapshot(savedAt: savedAt, value: "A")
        )
        let data: Data = try encoder.encode(envelope)
        try await seedRawData(data, savedAt, key, policy)

        let loaded: DomainCacheEnvelope<ContractSnapshot>? = try await sut.loadSnapshot(
            ContractSnapshot.self,
            key: key,
            policy: policy
        )

        XCTAssertEqual(loaded?.snapshot.value, "A")
        XCTAssertEqual(loaded?.savedAt, savedAt)
    }
}

struct ContractSnapshot: DomainCacheSnapshot, Equatable {
    let savedAt: Date
    let value: String
}
