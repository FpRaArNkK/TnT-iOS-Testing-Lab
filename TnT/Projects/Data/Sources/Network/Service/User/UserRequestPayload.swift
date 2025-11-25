//
//  UserRequestPayload.swift
//  Data
//
//  Created by 박민서 on 11/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct PostSocialLoginRequestPayload: Encodable {
    let socialType: String
    let fcmToken: String
    let socialAccessToken: String?
    let idToken: String?
}

struct PostSignUpRequestPayload: Encodable {
    let fcmToken: String
    let memberType: String
    let socialType: String
    let socialId: String
    let socialEmail: String
    let serviceAgreement: Bool
    let collectionAgreement: Bool
    let advertisementAgreement: Bool
    let name: String
    let birthday: String?
    let height: Double?
    let weight: Double?
    let cautionNote: String?
    let goalContents: [String]
}

struct PutMyInfoRequestPayload: Encodable {
    let removeImage: Bool
    let memberType: String
    let name: String
    let birthday: String?
    let height: Double?
    let weight: Double?
    let cautionNote: String?
    let goalContents: [String]
}

extension PostSocialEntity {
    func toRequestPayload() -> PostSocialLoginRequestPayload {
        .init(
            socialType: socialType.rawValue,
            fcmToken: fcmToken,
            socialAccessToken: socialAccessToken,
            idToken: idToken
        )
    }
}

extension PostSignUpEntity {
    func toRequestPayload() -> PostSignUpRequestPayload? {
        guard let fcmToken,
              let memberType,
              let socialType,
              let socialId,
              let socialEmail,
              let name else {
            return nil
        }

        return .init(
            fcmToken: fcmToken,
            memberType: memberType.englishName,
            socialType: socialType.rawValue,
            socialId: socialId,
            socialEmail: socialEmail,
            serviceAgreement: serviceAgreement,
            collectionAgreement: collectionAgreement,
            advertisementAgreement: advertisementAgreement,
            name: name,
            birthday: birthday?.replacingOccurrences(of: "/", with: "-"),
            height: height,
            weight: weight,
            cautionNote: cautionNote,
            goalContents: goalContents ?? []
        )
    }
}

extension EditUserInfoEntity {
    func toRequestPayload() -> PutMyInfoRequestPayload {
        .init(
            removeImage: removeImage,
            memberType: memberType.englishName,
            name: name,
            birthday: birthday?.toString(format: .yyyyMMdd),
            height: height,
            weight: weight,
            cautionNote: cautionNote,
            goalContents: goalContents ?? []
        )
    }
}
