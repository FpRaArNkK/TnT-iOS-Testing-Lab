//
//  TrainerUseCase.swift
//  Domain
//
//  Created by 박서연 on 2/8/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public protocol TrainerUseCase {
    func getVerifyInvitationCode(code: String) async throws -> InvitationCodeVerificationEntity
    func getTheFirstInvitationCode() async throws -> String
    func getReissuanceInvitationCode() async throws -> String
    func getDateSessionList(date: String) async throws -> GetDateSessionListEntity
    func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity
    func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity]
    func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity
    func postLesson(_ entity: PostLessonEntity) async throws
    func putCompleteLesson(lessonId: Int) async throws
}

// MARK: - TrainerUseCase Default 구현체
public struct DefaultTrainerUseCase: TrainerUseCase, TrainerRepository {
    
    private let trainerRepository: TrainerRepository
    
    public init (trainerRepository: TrainerRepository) {
        self.trainerRepository = trainerRepository
    }
    
    public func getVerifyInvitationCode(code: String) async throws -> InvitationCodeVerificationEntity {
        return try await trainerRepository.getVerifyInvitationCode(code: code)
    }
    
    public func getTheFirstInvitationCode() async throws -> String {
        return try await trainerRepository.getTheFirstInvitationCode()
    }
    
    public func getReissuanceInvitationCode() async throws -> String {
        return try await trainerRepository.getReissuanceInvitationCode()
    }
    
    public func getDateSessionList(date: String) async throws -> GetDateSessionListEntity {
        return try await trainerRepository.getDateSessionList(date: date)
    }
    
    public func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity {
        return try await trainerRepository.getConnectedTraineeInfo(trainerId: trainerId, traineeId: traineeId)
    }
    
    public func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity] {
        return try await trainerRepository.getMonthlyLessonList(year: year, month: month)
    }
    
    public func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        return try await trainerRepository.getActiveTraineesList()
    }
    
    public func postLesson(_ entity: PostLessonEntity) async throws {
        try await trainerRepository.postLesson(entity)
    }
    
    public func putCompleteLesson(lessonId: Int) async throws {
        try await trainerRepository.putCompleteLesson(lessonId: lessonId)
    }
}
