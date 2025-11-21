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

    func test_invitationCode_allowsEightCharacterUppercaseAlphaNumericInput() {
        XCTAssertTrue(sut.validateInvitationCode("ABCD1234"))
        XCTAssertTrue(sut.validateInvitationCode("12345678"))
    }

    func test_invitationCode_rejectsEmptyInput() {
        XCTAssertFalse(sut.validateInvitationCode(""))
    }

    func test_invitationCode_rejectsInputShorterThanEightCharacters() {
        XCTAssertFalse(sut.validateInvitationCode("ABC123"))
    }

    func test_invitationCode_rejectsLowercaseAndSpecialCharacters() {
        XCTAssertFalse(sut.validateInvitationCode("abcd1234"))
        XCTAssertFalse(sut.validateInvitationCode("ABCD-123"))
    }

    func test_startDate_allowsSlashFormattedDate() {
        XCTAssertTrue(sut.validateStartDate("2025/01/17"))
    }

    func test_startDate_rejectsEmptyInput() {
        XCTAssertFalse(sut.validateStartDate(""))
    }

    func test_startDate_rejectsClearlyInvalidText() {
        XCTAssertFalse(sut.validateStartDate("시작일"))
    }

    func test_ptCount_allowsValuesFrom0To99() {
        XCTAssertTrue(sut.validatePtCount("0"))
        XCTAssertTrue(sut.validatePtCount("15"))
        XCTAssertTrue(sut.validatePtCount("99"))
    }

    func test_ptCount_rejectsEmptyInput() {
        XCTAssertFalse(sut.validatePtCount(""))
    }

    func test_ptCount_rejectsValuesOutside0To99() {
        XCTAssertFalse(sut.validatePtCount("-1"))
        XCTAssertFalse(sut.validatePtCount("100"))
    }

    func test_ptCount_rejectsNonIntegerInput() {
        XCTAssertFalse(sut.validatePtCount("1.5"))
    }

    func test_trainingInfo_requiresValidDateAndCounts() {
        let result: TrainingInfoValidationResult = sut.validateTrainingInfo(
            startDate: "2025/01/17",
            currentCount: "4",
            totalCount: "10"
        )

        XCTAssertEqual(result.startDateState, .valid)
        XCTAssertEqual(result.currentCountState, .valid)
        XCTAssertEqual(result.totalCountState, .valid)
        XCTAssertTrue(result.isNextButtonEnabled)
    }

    func test_trainingInfo_marksCountsInvalidWhenCurrentExceedsTotal() {
        let result: TrainingInfoValidationResult = sut.validateTrainingInfo(
            startDate: "2025/01/17",
            currentCount: "11",
            totalCount: "10"
        )

        XCTAssertEqual(result.currentCountState, .invalid)
        XCTAssertEqual(result.totalCountState, .invalid)
        XCTAssertFalse(result.isNextButtonEnabled)
    }
}
