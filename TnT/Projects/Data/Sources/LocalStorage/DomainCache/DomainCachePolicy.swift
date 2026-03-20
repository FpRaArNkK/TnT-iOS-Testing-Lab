//
//  DomainCachePolicy.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct DomainCachePolicy: Sendable {
    let directoryName: String
    let maxEntryCount: Int
    let maxSnapshotAge: TimeInterval

}
