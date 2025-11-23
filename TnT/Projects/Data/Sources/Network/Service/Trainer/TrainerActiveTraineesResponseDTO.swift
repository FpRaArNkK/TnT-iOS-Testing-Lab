//
//  TrainerActiveTraineesResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/23/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct GetActiveTraineesListResDTO: Decodable {
    let trainees: [ActiveTraineeInfoResDTO]
}

struct ActiveTraineeInfoResDTO: Decodable {
    let id: Int
    let name: String
    let profileImageUrl: String
    let finishedPtCount: Int
    let totalPtCount: Int
    let memo: String
    let ptGoals: [String]
}

extension GetActiveTraineesListResDTO {
    func toEntity() -> GetActiveTraineesListResEntity {
        .init(trainees: trainees.map { $0.toEntity() })
    }
}

extension ActiveTraineeInfoResDTO {
    func toEntity() -> ActiveTraineeInfoResEntity {
        .init(
            id: id,
            name: name,
            profileImageUrl: profileImageUrl,
            finishedPtCount: finishedPtCount,
            totalPtCount: totalPtCount,
            memo: memo,
            ptGoals: ptGoals
        )
    }
}
