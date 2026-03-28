//
//  CoreDataDomainSnapshotStoreTests.swift
//  DataTests
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Data

final class CoreDataDomainSnapshotStoreTests: XCTestCase {
    func test_saveLoadAndRemoveSnapshotsAreNamespaceScoped() async throws {
        try await makeContract().assertSaveLoadAndRemoveSnapshotsAreNamespaceScoped()
    }

    func test_cleanupDeletesMalformedExpiredAndCapacityOverflowSnapshots() async throws {
        try await makeContract().assertCleanupDeletesMalformedExpiredAndCapacityOverflowSnapshots()
    }

    func test_cleanupDeletesExpiredSnapshotsFromOtherNamespaces() async throws {
        try await makeContract().assertCleanupDeletesExpiredSnapshotsFromOtherNamespaces()
    }

    func test_globalCleanupDeletesExpiredAndMalformedSnapshotsWithoutCapacityEviction() async throws {
        try await makeContract().assertGlobalCleanupDeletesExpiredAndMalformedSnapshotsWithoutCapacityEviction()
    }

    func test_loadSnapshotSupportsEnvelopeData() async throws {
        try await makeContract().assertLoadSnapshotSupportsEnvelopeData()
    }

    func test_diskBackedContainerCanLoadSavedSnapshot() async throws {
        let storeURL: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoreDataDomainSnapshotStoreTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("DomainCache.sqlite")
        let container: DomainCacheContainer = try .diskBacked(storeURL: storeURL)
        var readerContainer: DomainCacheContainer?
        addTeardownBlock {
            try? readerContainer?.closePersistentStores()
            try? container.closePersistentStores()
            try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent())
        }
        let policy: DomainCachePolicy = .init(directoryName: "DomainCache", maxEntryCount: 8, maxSnapshotAge: 60 * 60)
        let key: DomainCacheKey = .init(namespace: "session-A", components: ["profile"])
        let savedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)

        let writer: CoreDataDomainSnapshotStore = .init(container: container)
        try await writer.saveSnapshot(
            ContractSnapshot(savedAt: savedAt, value: "persisted"),
            key: key,
            policy: policy
        )

        try container.closePersistentStores()
        readerContainer = try .diskBacked(storeURL: storeURL)
        let reader: CoreDataDomainSnapshotStore = .init(container: try XCTUnwrap(readerContainer))
        let loaded: DomainCacheEnvelope<ContractSnapshot>? = try await reader.loadSnapshot(
            ContractSnapshot.self,
            key: key,
            policy: policy
        )

        XCTAssertEqual(loaded?.snapshot.value, "persisted")
    }
}

private func makeContract() throws -> DomainSnapshotStoreContract {
    let store: CoreDataDomainSnapshotStore = try .init(container: .inMemory())
    return DomainSnapshotStoreContract(
        makeStore: { store },
        seedRawData: { data, savedAt, key, policy in
            try await store.saveRawSnapshotData(data, savedAt: savedAt, key: key, policy: policy)
        },
        readRawData: { key, policy in
            try await store.rawSnapshotData(key: key, policy: policy)
        }
    )
}
