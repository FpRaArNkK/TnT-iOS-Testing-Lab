//
//  TrainerHomeResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/23/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct GetDateSessionListDTO: Decodable {
    let count: Int
    let date: String
    let lessons: [SessonDTO]
}

struct SessonDTO: Decodable {
    let ptLessonId: String
    let traineeId: String
    let traineeName: String
    let traineeProfileImageUrl: String
    let session: Int
    let startTime: String
    let endTime: String
    let isCompleted: Bool
}

extension GetDateSessionListDTO {
    func toEntity() -> GetDateSessionListEntity {
        GetDateSessionListEntity(
            count: count,
            date: date,
            lessons: lessons.map { $0.toEntity() }
        )
    }
}

extension SessonDTO {
    func toEntity() -> SessonEntity {
        SessonEntity(
            ptLessonId: ptLessonId,
            traineeId: traineeId,
            traineeName: traineeName,
            traineeProfileImageUrl: traineeProfileImageUrl,
            session: session,
            startTime: startTime.toDate(format: .ISO8601)?.toString(format: .a_HHmm) ?? "",
            endTime: endTime.toDate(format: .ISO8601)?.toString(format: .a_HHmm) ?? "",
            isCompleted: isCompleted
        )
    }
}
