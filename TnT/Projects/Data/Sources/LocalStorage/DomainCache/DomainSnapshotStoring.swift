//
//  DomainSnapshotStoring.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

protocol DomainSnapshotStoring: Sendable {
    func loadSnapshot<Snapshot: DomainCacheSnapshot>(
        _ type: Snapshot.Type,
        key: DomainCacheKey,
        policy: DomainCachePolicy
    ) async throws -> DomainCacheEnvelope<Snapshot>?

    func saveSnapshot<Snapshot: DomainCacheSnapshot>(
        _ snapshot: Snapshot,
        key: DomainCacheKey,
        policy: DomainCachePolicy
    ) async throws

    func removeSnapshots(namespace: String, policy: DomainCachePolicy) async throws
    func cleanupSnapshots(namespace: String, policy: DomainCachePolicy, now: Date) async throws
    func cleanupSnapshots(policy: DomainCachePolicy, now: Date) async throws
}
