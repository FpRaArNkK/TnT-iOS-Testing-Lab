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

    func test_invitationCodeInput_returnsEmptyStateAndDisablesButtons_whenCodeIsEmpty() {
        let result: InvitationCodeValidationResult = sut.validateInvitationCodeInput("")

        XCTAssertEqual(result.invitationCodeState, .empty)
        XCTAssertFalse(result.isVerifyButtonEnabled)
        XCTAssertFalse(result.isNextButtonEnabled)
    }

    func test_invitationCodeInput_returnsInvalidStateAndDisablesButtons_whenCodeFormatIsInvalid() {
        let result: InvitationCodeValidationResult = sut.validateInvitationCodeInput("abcd1234")

        XCTAssertEqual(result.invitationCodeState, .invalid)
        XCTAssertFalse(result.isVerifyButtonEnabled)
        XCTAssertFalse(result.isNextButtonEnabled)
    }

    func test_invitationCodeInput_enablesVerifyAndResetsNext_untilServerVerificationCompletes() {
        let result: InvitationCodeValidationResult = sut.validateInvitationCodeInput("ABCD1234")

        XCTAssertEqual(result.invitationCodeState, .valid)
        XCTAssertTrue(result.isVerifyButtonEnabled)
        XCTAssertFalse(result.isNextButtonEnabled)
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

    func test_makeConnectTrainerRequest_normalizesSlashDateAndParsesCounts() {
        let result: PostConnectTrainerReqDTO? = sut.makeConnectTrainerRequest(
            invitationCode: "ABCD1234",
            startDate: "2025/01/17",
            currentCount: "4",
            totalCount: "10"
        )

        XCTAssertEqual(result?.invitationCode, "ABCD1234")
        XCTAssertEqual(result?.startDate, "2025-01-17")
        XCTAssertEqual(result?.finishedPtCount, 4)
        XCTAssertEqual(result?.totalPtCount, 10)
    }

    func test_makeConnectTrainerRequest_returnsNil_whenCountsCannotBeParsed() {
        let result: PostConnectTrainerReqDTO? = sut.makeConnectTrainerRequest(
            invitationCode: "ABCD1234",
            startDate: "2025/01/17",
            currentCount: "네 번",
            totalCount: "10"
        )

        XCTAssertNil(result)
    }

    func test_verifyInvitationCode_returnsTrainerNameAndEnablesNext_whenServerVerificationSucceeds() async throws {
        let sut: DefaultTraineeUseCase = DefaultTraineeUseCase(
            trainerRepository: StubTrainerRepository(
                verifyInvitationCodeResult: .init(
                    isVerified: true,
                    trainerName: "민수 트레이너"
                )
            ),
            traineeRepository: StubTraineeRepository()
        )

        let result: InvitationCodeVerificationResult = try await sut.verifyTrainerInvitationCode("ABCD1234")

        XCTAssertEqual(result.invitationCodeState, .valid)
        XCTAssertEqual(result.trainerName, "민수 트레이너")
        XCTAssertTrue(result.isNextButtonEnabled)
    }

    func test_verifyInvitationCode_clearsTrainerNameAndDisablesNext_whenServerVerificationFails() async throws {
        let sut: DefaultTraineeUseCase = DefaultTraineeUseCase(
            trainerRepository: StubTrainerRepository(
                verifyInvitationCodeResult: .init(
                    isVerified: false,
                    trainerName: "민수 트레이너"
                )
            ),
            traineeRepository: StubTraineeRepository()
        )

        let result: InvitationCodeVerificationResult = try await sut.verifyTrainerInvitationCode("ABCD1234")

        XCTAssertEqual(result.invitationCodeState, .invalid)
        XCTAssertNil(result.trainerName)
        XCTAssertFalse(result.isNextButtonEnabled)
    }

    func test_verifyInvitationCode_treatsMissingTrainerNameAsInvalidResult() async throws {
        let sut: DefaultTraineeUseCase = DefaultTraineeUseCase(
            trainerRepository: StubTrainerRepository(
                verifyInvitationCodeResult: .init(
                    isVerified: true,
                    trainerName: nil
                )
            ),
            traineeRepository: StubTraineeRepository()
        )

        let result: InvitationCodeVerificationResult = try await sut.verifyTrainerInvitationCode("ABCD1234")

        XCTAssertEqual(result.invitationCodeState, .invalid)
        XCTAssertNil(result.trainerName)
        XCTAssertFalse(result.isNextButtonEnabled)
    }
}
