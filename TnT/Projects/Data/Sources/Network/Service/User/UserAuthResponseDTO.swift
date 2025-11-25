//
//  UserAuthResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct PostSocialLoginResDTO: Decodable {
    let sessionId: String?
    let socialId: String?
    let socialEmail: String?
    let socialType: String?
    let isSignUp: Bool
    let memberType: SessionMemberTypeDTO

    func toEntity() -> PostSocialLoginResEntity {
        .init(
            sessionId: sessionId,
            socialId: socialId,
            socialEmail: socialEmail,
            socialType: socialType,
            isSignUp: isSignUp,
            memberType: memberType.toEntity()
        )
    }
}

struct PostSignUpResDTO: Decodable {
    let memberType: String
    let sessionId: String
    let name: String
    let profileImageUrl: String?

    func toEntity() -> PostSignUpResEntity {
        .init(
            memberType: memberType,
            sessionId: sessionId,
            name: name,
            profileImageUrl: profileImageUrl
        )
    }
}
