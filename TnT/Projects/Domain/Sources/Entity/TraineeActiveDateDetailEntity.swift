//
//  TraineeActiveDateDetailEntity.swift
//  Domain
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct TraineeActiveDateDetailEntity: Equatable, Sendable {
    public let date: String
    public let sessionInfo: WorkoutListItemEntity?
    public let records: [RecordListItemEntity]

    public init(
        date: String,
        sessionInfo: WorkoutListItemEntity?,
        records: [RecordListItemEntity]
    ) {
        self.date = date
        self.sessionInfo = sessionInfo
        self.records = records
    }
}
