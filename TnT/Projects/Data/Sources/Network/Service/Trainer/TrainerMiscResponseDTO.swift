//
//  TrainerMiscResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct GetVerifyInvitationCodeResDTO: Decodable {
    let isVerified: Bool
    let trainerName: String?

    func toEntity() -> InvitationCodeVerificationEntity {
        .init(
            isVerified: isVerified,
            trainerName: trainerName
        )
    }
}

struct InvitationCodeResponseDTO: Decodable {
    let invitationCode: String
}

struct GetMonthlyLessonListResDTO: Decodable {
    let calendarPtLessonCounts: [DailyLessonCountResDTO]

    func toEntity() -> [DailyLessonCountEntity] {
        calendarPtLessonCounts.compactMap { $0.toEntity() }
    }
}

struct DailyLessonCountResDTO: Decodable {
    let date: String
    let count: Int

    func toEntity() -> DailyLessonCountEntity? {
        guard let parsedDate: Date = date.toDate(format: .yyyyMMdd) else { return nil }
        return .init(date: parsedDate, count: count)
    }
}
