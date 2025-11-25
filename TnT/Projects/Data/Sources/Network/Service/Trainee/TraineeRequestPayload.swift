//
//  TraineeRequestPayload.swift
//  Data
//
//  Created by 박민서 on 11/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct PostConnectTrainerRequestPayload: Encodable {
    let invitationCode: String
    let startDate: String
    let totalPtCount: Int
    let finishedPtCount: Int
}

struct PostTraineeDietRecordRequestPayload: Encodable {
    let date: String
    let dietType: String
    let memo: String
}

extension PostConnectTrainerEntity {
    func toRequestPayload() -> PostConnectTrainerRequestPayload {
        .init(
            invitationCode: invitationCode,
            startDate: startDate,
            totalPtCount: totalPtCount,
            finishedPtCount: finishedPtCount
        )
    }
}

extension PostTraineeDietRecordEntity {
    func toRequestPayload() -> PostTraineeDietRecordRequestPayload {
        .init(
            date: date,
            dietType: dietType,
            memo: memo
        )
    }
}
