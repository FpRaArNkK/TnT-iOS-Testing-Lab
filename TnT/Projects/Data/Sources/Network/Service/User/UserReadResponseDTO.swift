//
//  UserReadResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct GetSessionCheckResDTO: Decodable {
    let isConnected: Bool
    let memberType: SessionMemberTypeDTO

    func toEntity() -> SessionCheckEntity {
        .init(
            isConnected: isConnected,
            memberType: memberType.toEntity()
        )
    }
}

enum SessionMemberTypeDTO: String, Decodable {
    case trainer = "TRAINER"
    case trainee = "TRAINEE"
    case unregistered = "UNREGISTERED"
    case unknown = ""

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue: String = try container.decode(String.self)
        self = SessionMemberTypeDTO(rawValue: rawValue) ?? .unknown
    }

    func toEntity() -> SessionMemberType {
        switch self {
        case .trainer:
            return .trainer
        case .trainee:
            return .trainee
        case .unregistered:
            return .unregistered
        case .unknown:
            return .unknown
        }
    }
}

struct GetMyPageInfoResDTO: Decodable {
    let name: String
    let email: String
    let profileImageUrl: String
    let memberType: SessionMemberTypeDTO
    let socialType: String
    let trainer: TrainerInfoResDTO?
    let trainee: TraineeInfoResDTO?

    func toEntity() -> UserMyPageEntity {
        .init(
            name: name,
            email: email,
            profileImageUrl: profileImageUrl,
            memberType: memberType.toEntity(),
            socialType: socialType,
            trainer: trainer?.toEntity(),
            trainee: trainee?.toEntity()
        )
    }
}

struct TrainerInfoResDTO: Decodable {
    let activeTraineeCount: Int?
    let totalTraineeCount: Int?

    func toEntity() -> UserMyPageTrainerInfoEntity {
        .init(
            activeTraineeCount: activeTraineeCount,
            totalTraineeCount: totalTraineeCount
        )
    }
}

struct TraineeInfoResDTO: Decodable {
    let isConnected: Bool
    let birthday: String?
    let age: Int?
    let height: Double?
    let weight: Double?
    let cautionNote: String?
    let ptGoals: [String]

    func toEntity() -> UserMyPageTraineeInfoEntity {
        .init(
            isConnected: isConnected,
            birthday: birthday,
            age: age,
            height: height,
            weight: weight,
            cautionNote: cautionNote,
            ptGoals: ptGoals
        )
    }
}
