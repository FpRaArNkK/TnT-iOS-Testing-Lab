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

    func test_userName_allowsHangulEnglishAndSpaces() {
        XCTAssertTrue(sut.validateUserName("김철수"))
        XCTAssertTrue(sut.validateUserName("John Doe"))
        XCTAssertTrue(sut.validateUserName("김 철수"))
    }

    func test_userName_rejectsEmptyInput() {
        XCTAssertFalse(sut.validateUserName(""))
    }

    func test_userName_rejectsInputLongerThan15Characters() {
        let tooLongName: String = String(repeating: "가", count: 16)

        XCTAssertFalse(sut.validateUserName(tooLongName))
    }

    func test_userName_rejectsSpecialCharactersAndDigits() {
        XCTAssertFalse(sut.validateUserName("홍길동!"))
        XCTAssertFalse(sut.validateUserName("철수123"))
    }

    func test_userNameInput_returnsEmptyStateAndDisablesAction_whenInputIsEmpty() {
        let result: TextInputValidationResult = sut.validateUserNameInput("")

        XCTAssertEqual(result.fieldState, .empty)
        XCTAssertFalse(result.isActionEnabled)
    }

    func test_userNameInput_returnsValidStateAndEnablesAction_whenInputPassesPolicy() {
        let result: TextInputValidationResult = sut.validateUserNameInput("김철수")

        XCTAssertEqual(result.fieldState, .valid)
        XCTAssertTrue(result.isActionEnabled)
    }

    func test_userNameInput_returnsInvalidStateAndDisablesAction_whenInputFailsPolicy() {
        let result: TextInputValidationResult = sut.validateUserNameInput("김철수123")

        XCTAssertEqual(result.fieldState, .invalid)
        XCTAssertFalse(result.isActionEnabled)
    }

    func test_birthDate_allowsEmptyInput() {
        XCTAssertTrue(sut.validateBirthDate(""))
    }

    func test_birthDate_allowsSlashFormattedDate() {
        XCTAssertTrue(sut.validateBirthDate("1995/05/15"))
    }

    func test_birthDate_rejectsClearlyInvalidText() {
        XCTAssertFalse(sut.validateBirthDate("abcd"))
        XCTAssertFalse(sut.validateBirthDate("2025/13/40"))
    }

    func test_height_allowsThreeDigitInteger() {
        XCTAssertTrue(sut.validateHeight("165"))
        XCTAssertTrue(sut.validateHeight("180"))
    }

    func test_height_rejectsEmptyInput() {
        XCTAssertFalse(sut.validateHeight(""))
    }

    func test_height_rejectsValuesOutsideThreeDigitIntegerFormat() {
        XCTAssertFalse(sut.validateHeight("17"))
        XCTAssertFalse(sut.validateHeight("1750"))
        XCTAssertFalse(sut.validateHeight("175.5"))
    }

    func test_weight_allowsTwoOrThreeDigitsWithOptionalSingleDecimal() {
        XCTAssertTrue(sut.validateWeight("70"))
        XCTAssertTrue(sut.validateWeight("70.5"))
        XCTAssertTrue(sut.validateWeight("165.2"))
    }

    func test_weight_rejectsEmptyInput() {
        XCTAssertFalse(sut.validateWeight(""))
    }

    func test_weight_rejectsValuesOutsideSupportedFormat() {
        XCTAssertFalse(sut.validateWeight("7"))
        XCTAssertFalse(sut.validateWeight("70.55"))
        XCTAssertFalse(sut.validateWeight("1700"))
    }

    func test_precaution_allowsTextUpToConfiguredMaximumLength() {
        XCTAssertTrue(sut.validatePrecaution(String(repeating: "a", count: sut.getPrecautionMaxLength())))
    }

    func test_precaution_rejectsTextLongerThanConfiguredMaximumLength() {
        XCTAssertFalse(sut.validatePrecaution(String(repeating: "a", count: sut.getPrecautionMaxLength() + 1)))
    }

    func test_precautionInput_returnsEmptyStateAndDisablesAction_whenInputIsEmpty() {
        let result: TextInputValidationResult = sut.validatePrecautionInput("")

        XCTAssertEqual(result.fieldState, .empty)
        XCTAssertFalse(result.isActionEnabled)
    }

    func test_precautionInput_returnsValidStateAndEnablesAction_whenInputPassesPolicy() {
        let result: TextInputValidationResult = sut.validatePrecautionInput("무릎 통증이 있어요")

        XCTAssertEqual(result.fieldState, .valid)
        XCTAssertTrue(result.isActionEnabled)
    }

    func test_precautionInput_returnsInvalidStateAndDisablesAction_whenInputExceedsLimit() {
        let result: TextInputValidationResult = sut.validatePrecautionInput(
            String(repeating: "a", count: sut.getPrecautionMaxLength() + 1)
        )

        XCTAssertEqual(result.fieldState, .invalid)
        XCTAssertFalse(result.isActionEnabled)
    }

    func test_userName_maxLength_is15Characters() {
        XCTAssertEqual(sut.getMaxNameLength(), 15)
    }

    func test_basicInfo_allowsEmptyOptionalFields() {
        let result: BasicInfoValidationResult = sut.validateBasicInfo(
            birthDate: "",
            height: "",
            weight: ""
        )

        XCTAssertEqual(result.birthDateState, .empty)
        XCTAssertEqual(result.heightState, .empty)
        XCTAssertEqual(result.weightState, .empty)
        XCTAssertTrue(result.isNextButtonEnabled)
    }

    func test_basicInfo_marksOnlyInvalidFieldsAsInvalid() {
        let result: BasicInfoValidationResult = sut.validateBasicInfo(
            birthDate: "2025/13/40",
            height: "17",
            weight: "70.5"
        )

        XCTAssertEqual(result.birthDateState, .invalid)
        XCTAssertEqual(result.heightState, .invalid)
        XCTAssertEqual(result.weightState, .valid)
        XCTAssertFalse(result.isNextButtonEnabled)
    }
}
