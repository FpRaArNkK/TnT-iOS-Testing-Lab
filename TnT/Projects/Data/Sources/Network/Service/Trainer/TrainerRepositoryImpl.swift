//
//  TrainerRepositoryImpl.swift
//  Data
//
//  Created by 박민서 on 1/26/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import Dependencies

import Domain

/// 트레이너 관련 네트워크 요청을 처리하는 TrainerRepository 구현체
public struct TrainerRepositoryImpl: TrainerRepository {
    
    private let networkService: any NetworkServing
    
    public init() {
        self.networkService = NetworkService.shared
    }

    init(networkService: any NetworkServing) {
        self.networkService = networkService
    }
    
    public func getVerifyInvitationCode(code: String) async throws -> InvitationCodeVerificationEntity {
        let response: GetVerifyInvitationCodeResDTO = try await networkService.request(
            TrainerTargetType.getVerifyInvitationCode(code: code),
            decodingType: GetVerifyInvitationCodeResDTO.self
        )
        return response.toEntity()
    }
    
    public func getTheFirstInvitationCode() async throws -> String {
        let response: InvitationCodeResponseDTO = try await networkService.request(
            TrainerTargetType.getFirstInvitationCode,
            decodingType: InvitationCodeResponseDTO.self
        )
        return response.invitationCode
    }
    
    public func getReissuanceInvitationCode() async throws -> String {
        let response: InvitationCodeResponseDTO = try await networkService.request(
            TrainerTargetType.putReissuanceInvitationCode,
            decodingType: InvitationCodeResponseDTO.self
        )
        return response.invitationCode
    }
    
    public func getDateSessionList(date: String) async throws -> GetDateSessionListEntity {
        let response: GetDateSessionListDTO = try await networkService.request(
            TrainerTargetType.getDateLessonList(date: date),
            decodingType: GetDateSessionListDTO.self
        )
        return response.toEntity()
    }
    
    public func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity] {
        let response: GetMonthlyLessonListResDTO = try await networkService.request(
            TrainerTargetType.getMonthlyLessonList(year: year, month: month),
            decodingType: GetMonthlyLessonListResDTO.self
        )
        return response.toEntity()
    }
    
    public func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity {
        let response: GetConnectedTraineeInfoResponseDTO = try await networkService.request(
            TrainerTargetType.getConnectedTraineeInfo(trainerId: trainerId, traineeId: traineeId),
            decodingType: GetConnectedTraineeInfoResponseDTO.self
        )
        return response.toEntity()
    }
    
    public func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        let response: GetActiveTraineesListResDTO = try await networkService.request(
            TrainerTargetType.getActiveTraineesList,
            decodingType: GetActiveTraineesListResDTO.self
        )
        return response.toEntity()
    }
    
    public func postLesson(_ entity: PostLessonEntity) async throws {
        let _: EmptyResponse = try await networkService.request(
            TrainerTargetType.postLesson(entity: entity),
            decodingType: EmptyResponse.self
        )
    }
    
    public func putCompleteLesson(lessonId: Int) async throws {
        let _: EmptyResponse = try await networkService.request(
            TrainerTargetType.putCompleteLesson(lessonId: lessonId),
            decodingType: EmptyResponse.self
        )
    }
}
