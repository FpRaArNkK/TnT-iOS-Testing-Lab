//
//  TrainerRequestPayload.swift
//  Data
//
//  Created by 박민서 on 11/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct PostLessonRequestPayload: Encodable {
    let start: String
    let end: String
    let traineeId: Int
}

extension PostLessonEntity {
    func toRequestPayload() -> PostLessonRequestPayload {
        .init(
            start: start,
            end: end,
            traineeId: traineeId
        )
    }
}
