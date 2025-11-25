//
//  MutationRequestEntity.swift
//  Domain
//
//  Created by 박민서 on 11/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct PostLessonEntity: Equatable, Sendable {
    public let start: String
    public let end: String
    public let traineeId: Int

    public init(
        start: String,
        end: String,
        traineeId: Int
    ) {
        self.start = start
        self.end = end
        self.traineeId = traineeId
    }
}

public struct PostConnectTrainerEntity: Equatable, Sendable {
    public let invitationCode: String
    public let startDate: String
    public let totalPtCount: Int
    public let finishedPtCount: Int

    public init(
        invitationCode: String,
        startDate: String,
        totalPtCount: Int,
        finishedPtCount: Int
    ) {
        self.invitationCode = invitationCode
        self.startDate = startDate
        self.totalPtCount = totalPtCount
        self.finishedPtCount = finishedPtCount
    }
}

public struct PostTraineeDietRecordEntity: Equatable, Sendable {
    public let date: String
    public let dietType: String
    public let memo: String

    public init(
        date: String,
        dietType: String,
        memo: String
    ) {
        self.date = date
        self.dietType = dietType
        self.memo = memo
    }
}
