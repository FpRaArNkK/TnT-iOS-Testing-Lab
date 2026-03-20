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
    func test_contract_saveLoadAndRemoveSnapshotsAreNamespaceScoped() async throws {
        try await makeJSONContract().assertSaveLoadAndRemoveSnapshotsAreNamespaceScoped()
    }

    func test_contract_cleanupDeletesMalformedExpiredAndCapacityOverflowSnapshots() async throws {
        try await makeJSONContract().assertCleanupDeletesMalformedExpiredAndCapacityOverflowSnapshots()
    }

    func test_contract_loadSnapshotSupportsEnvelopeData() async throws {
        try await makeJSONContract().assertLoadSnapshotSupportsEnvelopeData()
    }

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
        let savedJSON: [String: Any] = try savedJSONObject(
            baseDirectory: baseDirectory,
            key: .init(namespace: "session-A", components: ["profile"]),
            policy: policy
        )
        XCTAssertNotNil(savedJSON["savedAt"])
        XCTAssertEqual(savedJSON["value"] as? String, "A")
        XCTAssertNil(savedJSON["snapshot"])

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

    func test_loadSnapshotSupportsEnvelopeJSON() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("JSONFileDomainSnapshotStoreTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let sut: JSONFileDomainSnapshotStore = .init(baseDirectory: baseDirectory)
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 8, maxSnapshotAge: 60 * 60)
        let key: DomainCacheKey = .init(namespace: "session-A", components: ["profile"])
        let savedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)

        try FileManager.default.createDirectory(
            at: baseDirectory.appendingPathComponent(policy.directoryName, isDirectory: true),
            withIntermediateDirectories: true
        )
        let encoder: JSONEncoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let envelope: DomainCacheEnvelope<FileSnapshot> = DomainCacheEnvelope(
            snapshot: FileSnapshot(savedAt: savedAt, value: "A")
        )
        let data: Data = try encoder.encode(envelope)
        try data.write(to: fileURL(baseDirectory: baseDirectory, key: key, policy: policy), options: .atomic)

        let loaded: DomainCacheEnvelope<FileSnapshot>? = try await sut.loadSnapshot(
            FileSnapshot.self,
            key: key,
            policy: policy
        )

        XCTAssertEqual(loaded?.snapshot.value, "A")
        XCTAssertEqual(loaded?.savedAt, savedAt)
    }
}

private struct FileSnapshot: DomainCacheSnapshot, Equatable {
    let savedAt: Date
    let value: String
}

private func savedJSONObject(
    baseDirectory: URL,
    key: DomainCacheKey,
    policy: DomainCachePolicy
) throws -> [String: Any] {
    let data: Data = try Data(contentsOf: fileURL(baseDirectory: baseDirectory, key: key, policy: policy))
    return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func fileURL(baseDirectory: URL, key: DomainCacheKey, policy: DomainCachePolicy) -> URL {
    baseDirectory
        .appendingPathComponent(policy.directoryName, isDirectory: true)
        .appendingPathComponent(key.fileName)
}

private extension JSONFileDomainSnapshotStoreTests {
    func makeJSONContract() throws -> DomainSnapshotStoreContract {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("JSONFileDomainSnapshotStoreContractTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let store: JSONFileDomainSnapshotStore = .init(baseDirectory: baseDirectory)
        return DomainSnapshotStoreContract(
            makeStore: { store },
            seedRawData: { data, _, key, policy in
                try FileManager.default.createDirectory(
                    at: baseDirectory.appendingPathComponent(policy.directoryName, isDirectory: true),
                    withIntermediateDirectories: true
                )
                try data.write(to: fileURL(baseDirectory: baseDirectory, key: key, policy: policy), options: .atomic)
            },
            readRawData: { key, policy in
                let url: URL = fileURL(baseDirectory: baseDirectory, key: key, policy: policy)
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                return try Data(contentsOf: url)
            }
        )
    }
}
