//
//  TrainerDateSessionEntity.swift
//  Domain
//
//  Created by 박민서 on 11/23/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct GetDateSessionListEntity: Equatable, Encodable, Sendable {
    public let id: String = UUID().uuidString
    public let count: Int
    public let date: String
    public let lessons: [SessonEntity]

    public init(
        count: Int,
        date: String,
        lessons: [SessonEntity]
    ) {
        self.count = count
        self.date = date
        self.lessons = lessons
    }
}

public struct SessonEntity: Equatable, Encodable, Sendable {
    public let id: String = UUID().uuidString
    public let ptLessonId: String
    public let traineeId: String
    public let traineeName: String
    public let traineeProfileImageUrl: String
    public let session: Int
    public let startTime: String
    public let endTime: String
    public var isCompleted: Bool

    public init(
        ptLessonId: String,
        traineeId: String,
        traineeName: String,
        traineeProfileImageUrl: String,
        session: Int,
        startTime: String,
        endTime: String,
        isCompleted: Bool
    ) {
        self.ptLessonId = ptLessonId
        self.traineeId = traineeId
        self.traineeName = traineeName
        self.traineeProfileImageUrl = traineeProfileImageUrl
        self.session = session
        self.startTime = startTime
        self.endTime = endTime
        self.isCompleted = isCompleted
    }
}
