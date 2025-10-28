//
//  UserDTOTests.swift
//  DomainTests
//
//  Created by 박민서 on 10/18/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Domain

final class UserDTOTests: XCTestCase {
    func test_signUpMapping_preservesCurrentLiveFields() throws {
        let entity = PostSignUpEntity(
            fcmToken: "fcm-token",
            memberType: .trainee,
            socialType: .apple,
            socialId: "social-id",
            socialEmail: "user@example.com",
            serviceAgreement: true,
            collectionAgreement: true,
            advertisementAgreement: false,
            name: "홍길동",
            birthday: "1995/05/15",
            height: 175.0,
            weight: 70.5,
            cautionNote: "무릎 주의",
            goalContents: nil
        )

        let dto = try XCTUnwrap(entity.toDTO())
        let data: Data = try JSONEncoder().encode(dto)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(object["fcmToken"] as? String, "fcm-token")
        XCTAssertEqual(object["memberType"] as? String, "TRAINEE")
        XCTAssertEqual(object["socialType"] as? String, "APPLE")
        XCTAssertEqual(object["socialId"] as? String, "social-id")
        XCTAssertEqual(object["socialEmail"] as? String, "user@example.com")
        XCTAssertEqual(object["birthday"] as? String, "1995-05-15")
        XCTAssertEqual(object["height"] as? Double, 175.0)
        XCTAssertEqual(object["weight"] as? Double, 70.5)
        XCTAssertEqual(object["cautionNote"] as? String, "무릎 주의")
        XCTAssertEqual(object["goalContents"] as? [String], [])
    }

    func test_signUpMapping_convertsSlashBirthdayToHyphenFormat() throws {
        let entity = PostSignUpEntity(
            fcmToken: "fcm-token",
            memberType: .trainee,
            socialType: .apple,
            socialId: "social-id",
            socialEmail: "user@example.com",
            serviceAgreement: true,
            collectionAgreement: true,
            advertisementAgreement: false,
            name: "홍길동",
            birthday: "1995/05/15"
        )

        let dto = try XCTUnwrap(entity.toDTO())
        let data: Data = try JSONEncoder().encode(dto)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(object["birthday"] as? String, "1995-05-15")
    }

    func test_signUpMapping_returnsNilWhenRequiredFieldsAreMissing() {
        let entity = PostSignUpEntity(
            memberType: .trainer,
            socialType: .kakao,
            socialId: "social-id",
            socialEmail: "user@example.com",
            serviceAgreement: true,
            collectionAgreement: true
        )

        XCTAssertNil(entity.toDTO())
    }

    func test_signUpRequestDTO_encodesRequiredRequestFields() throws {
        let dto = PostSignUpReqDTO(
            fcmToken: "token",
            memberType: "TRAINER",
            socialType: "KAKAO",
            socialId: "social-id",
            socialEmail: "user@example.com",
            serviceAgreement: true,
            collectionAgreement: true,
            advertisementAgreement: false,
            name: "홍길동",
            birthday: "1995-05-15",
            height: 180.0,
            weight: 75.0,
            cautionNote: "없음",
            goalContents: ["체중 감량"]
        )

        let data: Data = try JSONEncoder().encode(dto)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(object["memberType"] as? String, "TRAINER")
        XCTAssertEqual(object["socialType"] as? String, "KAKAO")
        XCTAssertEqual(object["name"] as? String, "홍길동")
    }

    func test_sessionCheckResponse_decodesTrainerMemberType() throws {
        let data: Data = Data("""
        {
          "isConnected": true,
          "memberType": "TRAINER"
        }
        """.utf8)

        let dto = try JSONDecoder().decode(GetSessionCheckResDTO.self, from: data)

        XCTAssertTrue(dto.isConnected)
        XCTAssertEqual(dto.memberType, .trainer)
    }

    func test_sessionCheckResponse_fallsBackToUnknownForUnexpectedMemberType() throws {
        let data: Data = Data("""
        {
          "isConnected": false,
          "memberType": "SOMETHING_ELSE"
        }
        """.utf8)

        let dto = try JSONDecoder().decode(GetSessionCheckResDTO.self, from: data)

        XCTAssertEqual(dto.memberType, .unknown)
    }

    func test_myPageResponse_decodesNestedTraineeProfileFields() throws {
        let data: Data = Data("""
        {
          "name": "홍길동",
          "email": "user@example.com",
          "profileImageUrl": "https://example.com/profile.png",
          "memberType": "TRAINEE",
          "socialType": "KAKAO",
          "trainer": null,
          "trainee": {
            "isConnected": true,
            "birthday": "1995-05-15",
            "age": 30,
            "height": 175.0,
            "weight": 70.5,
            "cautionNote": "무릎 주의",
            "ptGoals": ["체중 감량"]
          }
        }
        """.utf8)

        let dto = try JSONDecoder().decode(GetMyPageInfoResDTO.self, from: data)

        XCTAssertEqual(dto.memberType, .trainee)
        XCTAssertEqual(dto.trainee?.birthday, "1995-05-15")
        XCTAssertEqual(dto.trainee?.height, 175.0)
        XCTAssertEqual(dto.trainee?.weight, 70.5)
        XCTAssertEqual(dto.trainee?.ptGoals, ["체중 감량"])
    }
}
