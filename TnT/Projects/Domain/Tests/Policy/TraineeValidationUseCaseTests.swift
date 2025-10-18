//
//  TraineeValidationUseCaseTests.swift
//  DomainTests
//
//  Created by 박민서 on 10/18/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Domain

final class TraineeValidationUseCaseTests: XCTestCase {
    private let sut: DefaultTraineeUseCase = DefaultTraineeUseCase(
        trainerRepository: StubTrainerRepository(),
        traineeRepository: StubTraineeRepository()
    )

    func test_validateInvitationCode_acceptsUppercaseAlphaNumericEightDigits() {
        XCTAssertTrue(sut.validateInvitationCode("ABCD1234"))
        XCTAssertTrue(sut.validateInvitationCode("12345678"))
    }

    func test_validateInvitationCode_rejectsWrongLengthOrInvalidCharacters() {
        XCTAssertFalse(sut.validateInvitationCode(""))
        XCTAssertFalse(sut.validateInvitationCode("ABC123"))
        XCTAssertFalse(sut.validateInvitationCode("abcd1234"))
        XCTAssertFalse(sut.validateInvitationCode("ABCD-123"))
    }

    func test_validateStartDate_acceptsSlashFormattedDateOnly() {
        XCTAssertTrue(sut.validateStartDate("2025/01/17"))
        XCTAssertFalse(sut.validateStartDate(""))
        XCTAssertFalse(sut.validateStartDate("시작일"))
    }

    func test_validatePtCount_acceptsOnlyIntegerRangeZeroToNinetyNine() {
        XCTAssertTrue(sut.validatePtCount("0"))
        XCTAssertTrue(sut.validatePtCount("15"))
        XCTAssertTrue(sut.validatePtCount("99"))
        XCTAssertFalse(sut.validatePtCount(""))
        XCTAssertFalse(sut.validatePtCount("-1"))
        XCTAssertFalse(sut.validatePtCount("100"))
        XCTAssertFalse(sut.validatePtCount("1.5"))
    }
}
