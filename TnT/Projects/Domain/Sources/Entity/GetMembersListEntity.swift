//
//  GetMembersListEntity.swift
//  Domain
//
//  Created by 박서연 on 2/8/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct GetMembersListEntity: Encodable, Equatable {
    public let id: String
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
    
    public init(
        id: String = UUID().uuidString,
        name: String,
        email: String,
        profileImageUrl: String,
        birthday: String?,
        memberType: String,
        socialType: String,
        managementMember: Int,
        fellowMember: Int,
        trainerId: String,
        height: Double?,
        weight: Double?,
        cautionNote: String?,
        goalContents: [String]
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.profileImageUrl = profileImageUrl
        self.birthday = birthday
        self.memberType = memberType
        self.socialType = socialType
        self.managementMember = managementMember
        self.fellowMember = fellowMember
        self.trainerId = trainerId
        self.height = height
        self.weight = weight
        self.cautionNote = cautionNote
        self.goalContents = goalContents
    }
}

extension GetMembersListEntity {
    static func toDTO(entity: GetMembersListEntity) -> GetMembersListDTO {
        GetMembersListDTO(
            name: entity.name,
            email: entity.email,
            profileImageUrl: entity.profileImageUrl,
            birthday: entity.birthday ?? "",
            memberType: entity.memberType,
            socialType: entity.socialType,
            managementMember: entity.managementMember,
            fellowMember: entity.fellowMember,
            trainerId: entity.trainerId,
            height: entity.height ?? 0.0,
            weight: entity.weight ?? 0.0,
            cautionNote: entity.cautionNote ?? "",
            goalContents: entity.goalContents
        )
    }
}
