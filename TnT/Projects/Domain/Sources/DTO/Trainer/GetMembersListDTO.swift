//
//  GetMembersListDTO.swift
//  Domain
//
//  Created by 박서연 on 2/8/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

/// 트레이너 회원 조회 DTO
public struct GetMembersListDTO: Decodable {
    public let name: String
    public let email: String
    public let profileImageUrl: String
    public let birthday: String?
    public let memberType: String
    public let socialType: String
    public let managementMember: Int
    public let fellowMember: Int
    public let trainerId: String
    public let height: Double?
    public let weight: Double?
    public let cautionNote: String?
    public let goalContents: [String]
}

public extension GetMembersListDTO {
    static func toEntity(resEntity: GetMembersListDTO) -> GetMembersListEntity {
        GetMembersListEntity(
            name: resEntity.name,
            email: resEntity.email,
            profileImageUrl: resEntity.profileImageUrl,
            birthday: resEntity.birthday ?? "",
            memberType: resEntity.memberType,
            socialType: resEntity.socialType,
            managementMember: resEntity.managementMember,
            fellowMember: resEntity.fellowMember,
            trainerId: resEntity.trainerId,
            height: resEntity.height ?? 0.0,
            weight: resEntity.weight ?? 0.0,
            cautionNote: resEntity.cautionNote ?? "",
            goalContents: resEntity.goalContents
        )
    }
}
