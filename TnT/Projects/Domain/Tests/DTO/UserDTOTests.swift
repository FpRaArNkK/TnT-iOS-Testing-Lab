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
