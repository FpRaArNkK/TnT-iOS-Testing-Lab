//
//  CoreDataDomainSnapshotStore.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import CoreData
import Foundation

actor CoreDataDomainSnapshotStore: DomainSnapshotStoring {
    private let container: DomainCacheContainer
    private let context: NSManagedObjectContext
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(container: DomainCacheContainer) {
        self.container = container
        self.context = container.newBackgroundContext()

        let encoder: JSONEncoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder: JSONDecoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    init(inMemory: Bool = false) throws {
        let container: DomainCacheContainer = inMemory
            ? try .inMemory()
            : try .diskBacked(storeURL: Self.defaultStoreURL())
        self.init(container: container)
    }

    func loadSnapshot<Snapshot: DomainCacheSnapshot>(
        _ type: Snapshot.Type,
        key: DomainCacheKey,
        policy: DomainCachePolicy
    ) async throws -> DomainCacheEnvelope<Snapshot>? {
        try await context.perform { [context, decoder] in
            guard let record: NSManagedObject = try Self.record(
                key: key,
                policy: policy,
                in: context
            ), let data: Data = record.value(forKey: DomainCacheContainer.Record.snapshotData) as? Data else {
                return nil
            }

            if let envelope: DomainCacheEnvelope<Snapshot> = try? decoder.decode(
                DomainCacheEnvelope<Snapshot>.self,
                from: data
            ) {
                return envelope
            }

            let snapshot: Snapshot = try decoder.decode(Snapshot.self, from: data)
            return DomainCacheEnvelope(snapshot: snapshot)
        }
    }

    func saveSnapshot<Snapshot: DomainCacheSnapshot>(
        _ snapshot: Snapshot,
        key: DomainCacheKey,
        policy: DomainCachePolicy
    ) async throws {
        let data: Data = try encoder.encode(snapshot)
        try await saveRawSnapshotData(data, savedAt: snapshot.savedAt, key: key, policy: policy)
    }

    func removeSnapshots(namespace: String, policy: DomainCachePolicy) async throws {
        try await context.perform { [context] in
            let records: [NSManagedObject] = try Self.records(namespace: namespace, policy: policy, in: context)
            for record in records {
                context.delete(record)
            }
            try Self.saveIfNeeded(context)
        }
    }

    func cleanupSnapshots(namespace: String, policy: DomainCachePolicy, now: Date) async throws {
        try await performCleanup(namespace: namespace, policy: policy, now: now)
    }

    func cleanupSnapshots(policy: DomainCachePolicy, now: Date) async throws {
        try await performCleanup(namespace: nil, policy: policy, now: now)
    }
}

private extension CoreDataDomainSnapshotStore {
    func performCleanup(namespace: String?, policy: DomainCachePolicy, now: Date) async throws {
        try await context.perform { [context, decoder] in
            let namespaceStorageIdentifier: String? = namespace.map {
                DomainCacheKey(namespace: $0, components: []).namespaceStorageIdentifier
            }
            let records: [NSManagedObject] = try Self.records(policy: policy, in: context)
            var candidates: [(record: NSManagedObject, savedAt: Date)] = []

            for record in records {
                guard let storedNamespace: String = record.value(
                    forKey: DomainCacheContainer.Record.namespace
                ) as? String,
                DomainCacheKey.isCurrentNamespaceStorageIdentifier(storedNamespace) else {
                    context.delete(record)
                    continue
                }

                guard let data: Data = record.value(forKey: DomainCacheContainer.Record.snapshotData) as? Data,
                      let metadata: DomainCacheEnvelopeMetadata = try? decoder.decode(
                        DomainCacheEnvelopeMetadata.self,
                        from: data
                      ) else {
                    context.delete(record)
                    continue
                }

                guard now.timeIntervalSince(metadata.savedAt) <= policy.maxSnapshotAge else {
                    context.delete(record)
                    continue
                }

                record.setValue(metadata.savedAt, forKey: DomainCacheContainer.Record.savedAt)
                guard let namespaceStorageIdentifier,
                      storedNamespace == namespaceStorageIdentifier else { continue }
                candidates.append((record, metadata.savedAt))
            }

            let allowedEntryCount: Int = max(0, policy.maxEntryCount)
            if candidates.count > allowedEntryCount {
                let overflow: [(record: NSManagedObject, savedAt: Date)] = Array(candidates
                    .sorted { $0.savedAt < $1.savedAt }
                    .prefix(candidates.count - allowedEntryCount))
                for candidate in overflow {
                    context.delete(candidate.record)
                }
            }

            try Self.saveIfNeeded(context)
        }
    }
}

extension CoreDataDomainSnapshotStore {
    func saveRawSnapshotData(
        _ data: Data,
        savedAt: Date,
        key: DomainCacheKey,
        policy: DomainCachePolicy
    ) async throws {
        try await context.perform { [context] in
            let record: NSManagedObject = try Self.record(key: key, policy: policy, in: context)
                ?? NSManagedObject(entity: Self.entity(in: context), insertInto: context)
            record.setValue(key.fileName, forKey: DomainCacheContainer.Record.key)
            record.setValue(key.namespaceStorageIdentifier, forKey: DomainCacheContainer.Record.namespace)
            record.setValue(policy.directoryName, forKey: DomainCacheContainer.Record.policyDirectoryName)
            record.setValue(savedAt, forKey: DomainCacheContainer.Record.savedAt)
            record.setValue(data, forKey: DomainCacheContainer.Record.snapshotData)
            try Self.saveIfNeeded(context)
        }
    }

    func rawSnapshotData(key: DomainCacheKey, policy: DomainCachePolicy) async throws -> Data? {
        try await context.perform { [context] in
            try Self.record(key: key, policy: policy, in: context)?
                .value(forKey: DomainCacheContainer.Record.snapshotData) as? Data
        }
    }
}

private extension CoreDataDomainSnapshotStore {
    static func defaultStoreURL() -> URL {
        let baseDirectory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return baseDirectory
            .appendingPathComponent("DomainCache", isDirectory: true)
            .appendingPathComponent("DomainCache.sqlite")
    }

    static func entity(in context: NSManagedObjectContext) -> NSEntityDescription {
        NSEntityDescription.entity(
            forEntityName: DomainCacheContainer.Record.entityName,
            in: context
        )!
    }

    static func record(
        key: DomainCacheKey,
        policy: DomainCachePolicy,
        in context: NSManagedObjectContext
    ) throws -> NSManagedObject? {
        let request: NSFetchRequest<NSManagedObject> = fetchRequest()
        request.fetchLimit = 1
        request.predicate = NSPredicate(
            format: "%K == %@ AND %K == %@ AND %K == %@",
            DomainCacheContainer.Record.key,
            key.fileName,
            DomainCacheContainer.Record.namespace,
            key.namespaceStorageIdentifier,
            DomainCacheContainer.Record.policyDirectoryName,
            policy.directoryName
        )
        return try context.fetch(request).first
    }

    static func records(
        namespace: String,
        policy: DomainCachePolicy,
        in context: NSManagedObjectContext
    ) throws -> [NSManagedObject] {
        let request: NSFetchRequest<NSManagedObject> = fetchRequest()
        let key: DomainCacheKey = DomainCacheKey(namespace: namespace, components: [])
        request.predicate = NSPredicate(
            format: "%K IN %@ AND %K == %@",
            DomainCacheContainer.Record.namespace,
            [key.namespaceStorageIdentifier, namespace],
            DomainCacheContainer.Record.policyDirectoryName,
            policy.directoryName
        )
        return try context.fetch(request)
    }

    static func records(
        policy: DomainCachePolicy,
        in context: NSManagedObjectContext
    ) throws -> [NSManagedObject] {
        let request: NSFetchRequest<NSManagedObject> = fetchRequest()
        request.predicate = NSPredicate(
            format: "%K == %@",
            DomainCacheContainer.Record.policyDirectoryName,
            policy.directoryName
        )
        return try context.fetch(request)
    }

    static func fetchRequest() -> NSFetchRequest<NSManagedObject> {
        NSFetchRequest<NSManagedObject>(entityName: DomainCacheContainer.Record.entityName)
    }

    static func saveIfNeeded(_ context: NSManagedObjectContext) throws {
        guard context.hasChanges else { return }
        try context.save()
    }
}
