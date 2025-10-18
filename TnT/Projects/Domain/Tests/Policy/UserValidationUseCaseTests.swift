//
//  UserValidationUseCaseTests.swift
//  DomainTests
//
//  Created by 박민서 on 10/18/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Domain

final class UserValidationUseCaseTests: XCTestCase {
    private let sut: DefaultUserUseCase = DefaultUserUseCase(userRepostiory: StubUserRepository())

    func test_validateUserName_acceptsHangulEnglishAndSpaces() {
        XCTAssertTrue(sut.validateUserName("김철수"))
        XCTAssertTrue(sut.validateUserName("John Doe"))
        XCTAssertTrue(sut.validateUserName("김 철수"))
    }

    func test_validateUserName_rejectsEmptyLongOrSpecialCharacterInput() {
        let tooLongName: String = String(repeating: "가", count: 16)

        XCTAssertFalse(sut.validateUserName(""))
        XCTAssertFalse(sut.validateUserName(tooLongName))
        XCTAssertFalse(sut.validateUserName("홍길동!"))
        XCTAssertFalse(sut.validateUserName("철수123"))
    }

    func test_validateBirthDate_acceptsEmptyOrSlashFormattedDate() {
        XCTAssertTrue(sut.validateBirthDate(""))
        XCTAssertTrue(sut.validateBirthDate("1995/05/15"))
    }

    func test_validateBirthDate_rejectsInvalidDate() {
        XCTAssertFalse(sut.validateBirthDate("abcd"))
        XCTAssertFalse(sut.validateBirthDate("2025/13/40"))
    }

    func test_validateHeight_acceptsThreeDigitIntegerOnly() {
        XCTAssertTrue(sut.validateHeight("165"))
        XCTAssertTrue(sut.validateHeight("180"))
        XCTAssertFalse(sut.validateHeight(""))
        XCTAssertFalse(sut.validateHeight("17"))
        XCTAssertFalse(sut.validateHeight("1750"))
        XCTAssertFalse(sut.validateHeight("175.5"))
    }

    func test_validateWeight_acceptsTwoOrThreeDigitsWithOptionalSingleDecimal() {
        XCTAssertTrue(sut.validateWeight("70"))
        XCTAssertTrue(sut.validateWeight("70.5"))
        XCTAssertTrue(sut.validateWeight("165.2"))
        XCTAssertFalse(sut.validateWeight(""))
        XCTAssertFalse(sut.validateWeight("7"))
        XCTAssertFalse(sut.validateWeight("70.55"))
        XCTAssertFalse(sut.validateWeight("1700"))
    }

    func test_validatePrecaution_allowsTextUpToConfiguredMaximum() {
        XCTAssertTrue(sut.validatePrecaution(String(repeating: "a", count: sut.getPrecautionMaxLength())))
        XCTAssertFalse(sut.validatePrecaution(String(repeating: "a", count: sut.getPrecautionMaxLength() + 1)))
    }

    func test_getMaxNameLength_returnsCurrentPolicyValue() {
        XCTAssertEqual(sut.getMaxNameLength(), 15)
    }
}
