//
//  TrainerScheduleEntity.swift
//  Domain
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct InvitationCodeVerificationEntity: Equatable, Sendable {
    public let isVerified: Bool
    public let trainerName: String?

    public init(
        isVerified: Bool,
        trainerName: String?
    ) {
        self.isVerified = isVerified
        self.trainerName = trainerName
    }
}

public struct DailyLessonCountEntity: Equatable, Sendable {
    public let date: Date
    public let count: Int

    public init(
        date: Date,
        count: Int
    ) {
        self.date = date
        self.count = count
    }
}
