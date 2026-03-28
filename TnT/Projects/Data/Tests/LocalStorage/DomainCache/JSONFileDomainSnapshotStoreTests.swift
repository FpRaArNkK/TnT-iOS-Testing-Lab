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

    func test_contract_cleanupDeletesExpiredSnapshotsFromOtherNamespaces() async throws {
        try await makeJSONContract().assertCleanupDeletesExpiredSnapshotsFromOtherNamespaces()
    }

    func test_contract_globalCleanupDeletesExpiredAndMalformedSnapshotsWithoutCapacityEviction() async throws {
        try await makeJSONContract().assertGlobalCleanupDeletesExpiredAndMalformedSnapshotsWithoutCapacityEviction()
    }

    func test_contract_loadSnapshotSupportsEnvelopeData() async throws {
        try await makeJSONContract().assertLoadSnapshotSupportsEnvelopeData()
    }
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
