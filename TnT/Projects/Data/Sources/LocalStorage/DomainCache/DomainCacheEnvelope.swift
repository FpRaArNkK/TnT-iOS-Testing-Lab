//
//  DomainCacheEnvelope.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

protocol DomainCacheSnapshot: Codable, Sendable {
    var savedAt: Date { get }
}

struct DomainCacheEnvelope<Snapshot: DomainCacheSnapshot>: Codable, Sendable {
    let savedAt: Date
    let snapshot: Snapshot

    init(snapshot: Snapshot) {
        self.savedAt = snapshot.savedAt
        self.snapshot = snapshot
    }
}

struct DomainCacheEnvelopeMetadata: Decodable {
    let savedAt: Date
}
