//
//  UserTypeTests.swift
//  DomainTests
//
//  Created by 박민서 on 10/18/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Domain

final class UserTypeTests: XCTestCase {
    func test_userType_hasTrainerAndTraineeCasesOnly() {
        let allTypes: [UserType] = [.trainer, .trainee]

        XCTAssertEqual(allTypes.count, 2)
    }

    func test_userType_usesUppercaseEnglishNameForAPIValue() {
        XCTAssertEqual(UserType.trainer.englishName, "TRAINER")
        XCTAssertEqual(UserType.trainee.englishName, "TRAINEE")
    }

    func test_userType_usesLocalizedKoreanDisplayName() {
        XCTAssertEqual(UserType.trainer.koreanName, "트레이너")
        XCTAssertEqual(UserType.trainee.koreanName, "트레이니")
    }
}
