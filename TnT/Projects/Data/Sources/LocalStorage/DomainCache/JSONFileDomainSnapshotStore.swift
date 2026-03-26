//
//  JSONFileDomainSnapshotStore.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

actor JSONFileDomainSnapshotStore: DomainSnapshotStoring {
    private let fileManager: FileManager
    private let baseDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil
    ) {
        self.fileManager = fileManager
        self.baseDirectory = baseDirectory
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)

        let encoder: JSONEncoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder: JSONDecoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func loadSnapshot<Snapshot: DomainCacheSnapshot>(
        _ type: Snapshot.Type,
        key: DomainCacheKey,
        policy: DomainCachePolicy
    ) async throws -> DomainCacheEnvelope<Snapshot>? {
        let fileURL: URL = fileURL(for: key, policy: policy)
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }

        let data: Data = try Data(contentsOf: fileURL)
        if let envelope: DomainCacheEnvelope<Snapshot> = try? decoder.decode(
            DomainCacheEnvelope<Snapshot>.self,
            from: data
        ) {
            return envelope
        }

        let snapshot: Snapshot = try decoder.decode(Snapshot.self, from: data)
        return DomainCacheEnvelope(snapshot: snapshot)
    }

    func saveSnapshot<Snapshot: DomainCacheSnapshot>(
        _ snapshot: Snapshot,
        key: DomainCacheKey,
        policy: DomainCachePolicy
    ) async throws {
        try fileManager.createDirectory(
            at: cacheDirectory(for: policy),
            withIntermediateDirectories: true
        )

        let data: Data = try encoder.encode(snapshot)
        try data.write(to: fileURL(for: key, policy: policy), options: .atomic)
    }

    func removeSnapshots(namespace: String, policy: DomainCachePolicy) async throws {
        let directory: URL = cacheDirectory(for: policy)
        guard fileManager.fileExists(atPath: directory.path) else { return }

        let fileURLs: [URL] = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        let key: DomainCacheKey = DomainCacheKey(
            namespace: namespace,
            components: []
        )

        for fileURL in fileURLs where
            fileURL.lastPathComponent.hasPrefix(key.namespaceFilePrefix)
            || fileURL.lastPathComponent.hasPrefix(key.legacyNamespaceFilePrefix) {
            try fileManager.removeItem(at: fileURL)
        }
    }

    func cleanupSnapshots(namespace: String, policy: DomainCachePolicy, now: Date) async throws {
        try performCleanup(namespace: namespace, policy: policy, now: now)
    }

    func cleanupSnapshots(policy: DomainCachePolicy, now: Date) async throws {
        try performCleanup(namespace: nil, policy: policy, now: now)
    }
}

private extension JSONFileDomainSnapshotStore {
    func performCleanup(namespace: String?, policy: DomainCachePolicy, now: Date) throws {
        let directory: URL = cacheDirectory(for: policy)
        guard fileManager.fileExists(atPath: directory.path) else { return }

        let prefix: String? = namespace.map {
            DomainCacheKey(namespace: $0, components: []).namespaceFilePrefix
        }
        let fileURLs: [URL] = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )

        var candidates: [(url: URL, savedAt: Date)] = []
        for fileURL in fileURLs {
            let storageIdentifier: String = fileURL.lastPathComponent
                .components(separatedBy: "__")
                .first ?? ""
            guard DomainCacheKey.isCurrentNamespaceStorageIdentifier(storageIdentifier) else {
                try fileManager.removeItem(at: fileURL)
                continue
            }

            guard let data: Data = try? Data(contentsOf: fileURL),
                  let metadata: DomainCacheEnvelopeMetadata = try? decoder.decode(
                    DomainCacheEnvelopeMetadata.self,
                    from: data
                  ) else {
                try fileManager.removeItem(at: fileURL)
                continue
            }

            guard now.timeIntervalSince(metadata.savedAt) <= policy.maxSnapshotAge else {
                try fileManager.removeItem(at: fileURL)
                continue
            }

            guard let prefix, fileURL.lastPathComponent.hasPrefix(prefix) else { continue }
            candidates.append((fileURL, metadata.savedAt))
        }

        let allowedEntryCount: Int = max(0, policy.maxEntryCount)
        guard candidates.count > allowedEntryCount else { return }

        let expiredByCapacity: [(url: URL, savedAt: Date)] = Array(candidates
            .sorted { $0.savedAt < $1.savedAt }
            .prefix(candidates.count - allowedEntryCount))

        for candidate in expiredByCapacity {
            try fileManager.removeItem(at: candidate.url)
        }
    }
}

private extension JSONFileDomainSnapshotStore {
    func cacheDirectory(for policy: DomainCachePolicy) -> URL {
        baseDirectory.appendingPathComponent(policy.directoryName, isDirectory: true)
    }

    func fileURL(for key: DomainCacheKey, policy: DomainCachePolicy) -> URL {
        cacheDirectory(for: policy).appendingPathComponent(key.fileName)
    }
}
