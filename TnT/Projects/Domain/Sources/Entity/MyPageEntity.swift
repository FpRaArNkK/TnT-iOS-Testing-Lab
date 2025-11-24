//
//  MyPageEntity.swift
//  Domain
//
//  Created by 박민서 on 2/12/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct UserMyPageEntity: Equatable, Sendable {
    public let name: String
    public let email: String
    public let profileImageUrl: String
    public let memberType: SessionMemberType
    public let socialType: String
    public let trainer: UserMyPageTrainerInfoEntity?
    public let trainee: UserMyPageTraineeInfoEntity?

    public init(
        name: String,
        email: String,
        profileImageUrl: String,
        memberType: SessionMemberType,
        socialType: String,
        trainer: UserMyPageTrainerInfoEntity?,
        trainee: UserMyPageTraineeInfoEntity?
    ) {
        self.name = name
        self.email = email
        self.profileImageUrl = profileImageUrl
        self.memberType = memberType
        self.socialType = socialType
        self.trainer = trainer
        self.trainee = trainee
    }

    public func toTraineeEntity() -> TraineeMyPageEntity {
        .init(
            isConnected: trainee?.isConnected ?? false,
            name: name,
            profileImageUrl: profileImageUrl,
            socialType: socialType
        )
    }

    public func toTrainerEntity() -> TrainerMyPageEntity {
        .init(
            name: name,
            profileImageUrl: profileImageUrl,
            socialType: socialType,
            activeTraineeCount: trainer?.activeTraineeCount,
            totalTraineeCount: trainer?.totalTraineeCount
        )
    }
}

public struct UserMyPageTrainerInfoEntity: Equatable, Sendable {
    public let activeTraineeCount: Int?
    public let totalTraineeCount: Int?

    public init(
        activeTraineeCount: Int?,
        totalTraineeCount: Int?
    ) {
        self.activeTraineeCount = activeTraineeCount
        self.totalTraineeCount = totalTraineeCount
    }
}

public struct UserMyPageTraineeInfoEntity: Equatable, Sendable {
    public let isConnected: Bool
    public let birthday: String?
    public let age: Int?
    public let height: Double?
    public let weight: Double?
    public let cautionNote: String?
    public let ptGoals: [String]

    public init(
        isConnected: Bool,
        birthday: String?,
        age: Int?,
        height: Double?,
        weight: Double?,
        cautionNote: String?,
        ptGoals: [String]
    ) {
        self.isConnected = isConnected
        self.birthday = birthday
        self.age = age
        self.height = height
        self.weight = weight
        self.cautionNote = cautionNote
        self.ptGoals = ptGoals
    }
}

public struct TraineeMyPageEntity: Equatable, Sendable {
    /// 트레이니 연결 여부
    public let isConnected: Bool
    /// 트레이니 이름
    public let name: String
    /// 트레이니 프로필 이미지 URL
    public let profileImageUrl: String
    /// 소셜 타입
    public let socialType: String
}

public struct TrainerMyPageEntity: Equatable, Sendable {
    /// 트레이너 이름
    public let name: String
    /// 트레이너 프로필 이미지 URL
    public let profileImageUrl: String
    /// 소셜 타입
    public let socialType: String
    /// 관리 중인 회원 수
    public let activeTraineeCount: Int?
    /// 함께했던 회원 수
    public let totalTraineeCount: Int?

    public init(
        name: String,
        profileImageUrl: String,
        socialType: String,
        activeTraineeCount: Int?,
        totalTraineeCount: Int?
    ) {
        self.name = name
        self.profileImageUrl = profileImageUrl
        self.socialType = socialType
        self.activeTraineeCount = activeTraineeCount
        self.totalTraineeCount = totalTraineeCount
    }
}
