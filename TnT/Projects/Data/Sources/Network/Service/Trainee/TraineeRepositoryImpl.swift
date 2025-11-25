//
//  TraineeRepositoryImpl.swift
//  Data
//
//  Created by 박민서 on 1/27/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import Dependencies

import Domain

struct PostConnectTrainerResponseDTO: Decodable {
    let trainerName: String
    let traineeName: String
    let trainerProfileImageUrl: String
    let traineeProfileImageUrl: String

    func toEntity() -> ConnectionInfoEntity {
        .init(
            trainerName: trainerName,
            traineeName: traineeName,
            trainerProfileImageUrl: trainerProfileImageUrl,
            traineeProfileImageUrl: traineeProfileImageUrl
        )
    }
}

/// 트레이니 관련 네트워크 요청을 처리하는 TraineeRepository 구현체
public struct TraineeRepositoryImpl: TraineeRepository {
    private let networkService: any NetworkServing
    
    public init() {
        self.networkService = NetworkService.shared
    }

    init(networkService: any NetworkServing) {
        self.networkService = networkService
    }
    
    public func postConnectTrainer(_ entity: PostConnectTrainerEntity) async throws -> ConnectionInfoEntity {
        let response: PostConnectTrainerResponseDTO = try await networkService.request(
            TraineeTargetType.postConnectTrainer(entity: entity),
            decodingType: PostConnectTrainerResponseDTO.self
        )
        return response.toEntity()
    }
    
    public func postTraineeDietRecord(_ entity: PostTraineeDietRecordEntity, imgData: Data?) async throws {
        let _: EmptyResponse = try await networkService.request(
            TraineeTargetType.postTraineeDietRecord(entity: entity, imgData: imgData),
            decodingType: EmptyResponse.self
        )
    }
    
    public func getActiveDateList(startDate: String, endDate: String) async throws -> [Date] {
        let response: GetActiveDateListResDTO = try await networkService.request(
            TraineeTargetType.getActiveDateList(startDate: startDate, endDate: endDate),
            decodingType: GetActiveDateListResDTO.self
        )
        return response.toDates()
    }
    
    public func getActiveDateDetail(date: String) async throws -> TraineeActiveDateDetailEntity {
        let response: GetActiveDateDetailResDTO = try await networkService.request(
            TraineeTargetType.getActiveDateDetail(date: date),
            decodingType: GetActiveDateDetailResDTO.self
        )
        return response.toEntity()
    }
    
    public func getDietRecordDetail(dietId: Int) async throws -> RecordListItemEntity {
        let response: DietResDTO = try await networkService.request(
            TraineeTargetType.getDietRecordDetail(dietId: dietId),
            decodingType: DietResDTO.self
        )
        return response.toEntity()
    }
}
