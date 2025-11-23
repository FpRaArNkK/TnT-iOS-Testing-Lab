//
//  ConnectedTraineeInfoResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/23/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct GetConnectedTraineeInfoResponseDTO: Decodable {
    let trainer: ConnectTrainerInfoDTO
    let trainee: ConnectTraineeInfoDTO
}

struct ConnectTrainerInfoDTO: Decodable {
    let trainerName: String
    let trainerProfileImageUrl: String
}

struct ConnectTraineeInfoDTO: Decodable {
    let traineeName: String
    let traineeProfileImageUrl: String
    let age: Int?
    let height: Double?
    let weight: Double?
    let ptGoal: String?
    let cautionNote: String?
}

extension GetConnectedTraineeInfoResponseDTO {
    func toEntity() -> ConnectedTraineeInfoEntity {
        ConnectedTraineeInfoEntity(
            connectionInfo: .init(
                trainerName: trainer.trainerName,
                traineeName: trainee.traineeName,
                trainerProfileImageUrl: trainer.trainerProfileImageUrl,
                traineeProfileImageUrl: trainee.traineeProfileImageUrl
            ),
            traineeProfile: trainee.toEntity()
        )
    }
}

extension ConnectTraineeInfoDTO {
    func toEntity() -> ConnectedTraineeProfileEntity {
        let normalizedHeight: Double? = height == 0 ? nil : height
        let normalizedWeight: Double? = weight == 0 ? nil : weight
        return .init(
            traineeName: traineeName,
            imageUrl: traineeProfileImageUrl,
            age: age,
            height: normalizedHeight,
            weight: normalizedWeight,
            ptGoal: ptGoal ?? "",
            cautionNote: cautionNote
        )
    }
}
