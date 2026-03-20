//
//  JSONFileDomainSnapshotStoreTests.swift
//  DataTests
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Data

final class JSONFileDomainSnapshotStoreTests: XCTestCase {
    func test_saveLoadAndRemoveSnapshotsAreNamespaceScoped() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("JSONFileDomainSnapshotStoreTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let sut: JSONFileDomainSnapshotStore = .init(baseDirectory: baseDirectory)
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 8, maxSnapshotAge: 60 * 60)
        let savedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)

        try await sut.saveSnapshot(
            FileSnapshot(savedAt: savedAt, value: "A"),
            key: .init(namespace: "session-A", components: ["profile"]),
            policy: policy
        )
        try await sut.saveSnapshot(
            FileSnapshot(savedAt: savedAt, value: "B"),
            key: .init(namespace: "session-B", components: ["profile"]),
            policy: policy
        )

        let loadedA: DomainCacheEnvelope<FileSnapshot>? = try await sut.loadSnapshot(
            FileSnapshot.self,
            key: .init(namespace: "session-A", components: ["profile"]),
            policy: policy
        )
        XCTAssertEqual(loadedA?.snapshot.value, "A")

        try await sut.removeSnapshots(namespace: "session-A", policy: policy)

        let removedA: DomainCacheEnvelope<FileSnapshot>? = try await sut.loadSnapshot(
            FileSnapshot.self,
            key: .init(namespace: "session-A", components: ["profile"]),
            policy: policy
        )
        let retainedB: DomainCacheEnvelope<FileSnapshot>? = try await sut.loadSnapshot(
            FileSnapshot.self,
            key: .init(namespace: "session-B", components: ["profile"]),
            policy: policy
        )
        XCTAssertNil(removedA)
        XCTAssertEqual(retainedB?.snapshot.value, "B")
    }

    func test_cleanupDeletesMalformedExpiredAndCapacityOverflowSnapshots() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("JSONFileDomainSnapshotStoreTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let sut: JSONFileDomainSnapshotStore = .init(baseDirectory: baseDirectory)
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 1, maxSnapshotAge: 60)
        let now: Date = Date(timeIntervalSince1970: 1_700_000_000)

        try await sut.saveSnapshot(
            FileSnapshot(savedAt: now.addingTimeInterval(-120), value: "expired"),
            key: .init(namespace: "session-A", components: ["expired"]),
            policy: policy
        )
        try await sut.saveSnapshot(
            FileSnapshot(savedAt: now.addingTimeInterval(-2), value: "oldest"),
            key: .init(namespace: "session-A", components: ["oldest"]),
            policy: policy
        )
        try await sut.saveSnapshot(
            FileSnapshot(savedAt: now.addingTimeInterval(-1), value: "newest"),
            key: .init(namespace: "session-A", components: ["newest"]),
            policy: policy
        )

        let malformedURL: URL = baseDirectory
            .appendingPathComponent("DomainCache", isDirectory: true)
            .appendingPathComponent(DomainCacheKey(namespace: "session-A", components: ["malformed"]).fileName)
        try Data("broken".utf8).write(to: malformedURL, options: .atomic)

        try await sut.cleanupSnapshots(namespace: "session-A", policy: policy, now: now)

        let expired: DomainCacheEnvelope<FileSnapshot>? = try await sut.loadSnapshot(
            FileSnapshot.self,
            key: .init(namespace: "session-A", components: ["expired"]),
            policy: policy
        )
        let oldest: DomainCacheEnvelope<FileSnapshot>? = try await sut.loadSnapshot(
            FileSnapshot.self,
            key: .init(namespace: "session-A", components: ["oldest"]),
            policy: policy
        )
        let newest: DomainCacheEnvelope<FileSnapshot>? = try await sut.loadSnapshot(
            FileSnapshot.self,
            key: .init(namespace: "session-A", components: ["newest"]),
            policy: policy
        )

        XCTAssertNil(expired)
        XCTAssertNil(oldest)
        XCTAssertFalse(FileManager.default.fileExists(atPath: malformedURL.path))
        XCTAssertEqual(newest?.snapshot.value, "newest")
    }
}

private struct FileSnapshot: DomainCacheSnapshot, Equatable {
    let savedAt: Date
    let value: String
}
