//
//  TraineeInvitationCodeInputFeatureTests.swift
//  PresentationTests
//
//  Created by 박민서 on 12/1/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import DesignSystem
import DIContainer
import Domain
import XCTest
@testable import Presentation

@MainActor
final class TraineeInvitationCodeInputFeatureTests: XCTestCase {
    func test_invitationCodeBinding_resetsTrainerContext_andEnablesVerify_whenInputIsValid() async {
        let store: TestStoreOf<TraineeInvitationCodeInputFeature> = TestStore(
            initialState: TraineeInvitationCodeInputFeature.State(
                invitationCode: "",
                trainerName: "기존 트레이너",
                view_invitationCodeStatus: .valid,
                view_textFieldFooterText: "기존 메세지",
                view_isVerityButtonEnabled: false,
                view_isNextButtonEnabled: true
            )
        ) {
            TraineeInvitationCodeInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                validateInvitationCodeInputResult: { _ in
                    InvitationCodeValidationResult(
                        invitationCodeState: .valid,
                        isVerifyButtonEnabled: true,
                        isNextButtonEnabled: false
                    )
                }
            )
        }

        await store.send(.view(.binding(.set(\.invitationCode, "ABCD1234")))) {
            $0.invitationCode = "ABCD1234"
            $0.trainerName = nil
            $0.view_invitationCodeStatus = .filled
            $0.view_textFieldFooterText = ""
            $0.view_isVerityButtonEnabled = true
            $0.view_isNextButtonEnabled = false
        }
    }

    func test_invitationCodeBinding_marksFieldInvalid_andDisablesActions_whenInputIsInvalid() async {
        let store: TestStoreOf<TraineeInvitationCodeInputFeature> = TestStore(
            initialState: TraineeInvitationCodeInputFeature.State(
                view_invitationCodeStatus: .filled,
                view_isVerityButtonEnabled: true,
                view_isNextButtonEnabled: true
            )
        ) {
            TraineeInvitationCodeInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                validateInvitationCodeInputResult: { _ in
                    InvitationCodeValidationResult(
                        invitationCodeState: .invalid,
                        isVerifyButtonEnabled: false,
                        isNextButtonEnabled: false
                    )
                }
            )
        }

        await store.send(.view(.binding(.set(\.invitationCode, "abcd1234")))) {
            $0.invitationCode = "abcd1234"
            $0.trainerName = nil
            $0.view_invitationCodeStatus = .invalid
            $0.view_textFieldFooterText = ""
            $0.view_isVerityButtonEnabled = false
            $0.view_isNextButtonEnabled = false
        }
    }

    func test_applyVerificationResult_updatesStateForSuccessfulVerification() async {
        let verificationResult: InvitationCodeVerificationResult = InvitationCodeVerificationResult(
            invitationCodeState: .valid,
            trainerName: "민수 트레이너",
            isNextButtonEnabled: true
        )

        let store: TestStoreOf<TraineeInvitationCodeInputFeature> = TestStore(
            initialState: TraineeInvitationCodeInputFeature.State(
                invitationCode: "ABCD1234",
                view_invitationCodeStatus: .filled,
                view_isVerityButtonEnabled: true
            )
        ) {
            TraineeInvitationCodeInputFeature()
        }

        await store.send(.api(.applyVerificationResult(verificationResult))) {
            $0.view_textFieldFooterText = "인증에 성공했습니다"
            $0.view_invitationCodeStatus = .valid
            $0.view_isNextButtonEnabled = true
            $0.trainerName = "민수 트레이너"
        }
    }

    func test_tapVerifyButton_keepsRetryableState_whenVerificationThrows() async {
        let store: TestStoreOf<TraineeInvitationCodeInputFeature> = TestStore(
            initialState: TraineeInvitationCodeInputFeature.State(
                invitationCode: "ABCD1234",
                view_invitationCodeStatus: .filled,
                view_isFieldFocused: true,
                view_isVerityButtonEnabled: true
            )
        ) {
            TraineeInvitationCodeInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                verifyTrainerInvitationCodeHandler: { _ in
                    throw TestError.forcedFailure
                }
            )
        }

        await store.send(TraineeInvitationCodeInputFeature.Action.view(.tapVerifyButton))
        await store.receive(TraineeInvitationCodeInputFeature.Action.view(.setFocus(false))) {
            $0.view_isFieldFocused = false
        }
        await store.receive(TraineeInvitationCodeInputFeature.Action.api(.verifyInvitationCode(code: "ABCD1234")))
        await store.receive(TraineeInvitationCodeInputFeature.Action.api(.applyVerificationFailure)) {
            $0.view_textFieldFooterText = "인증 중 문제가 발생했어요. 다시 시도해주세요."
            $0.view_invitationCodeStatus = TTextField.Status.filled
            $0.view_isNextButtonEnabled = false
            $0.trainerName = nil
        }
    }

    func test_tapNextButton_routesToTrainingInfo_afterVerificationSucceeds() async {
        let store: TestStoreOf<TraineeInvitationCodeInputFeature> = TestStore(
            initialState: TraineeInvitationCodeInputFeature.State(
                invitationCode: "ABCD1234",
                trainerName: "민수 트레이너",
                view_invitationCodeStatus: .valid,
                view_isVerityButtonEnabled: true,
                view_isNextButtonEnabled: true
            )
        ) {
            TraineeInvitationCodeInputFeature()
        }

        await store.send(.view(.tapNextButton))
        await store.receive(.setNavigating(.trainingInfoInput(trainerName: "민수 트레이너", invitationCode: "ABCD1234")))
    }

    func test_navBarAction_presentsDropAlert_onlyAfterVerificationSucceeds() async {
        let store: TestStoreOf<TraineeInvitationCodeInputFeature> = TestStore(
            initialState: TraineeInvitationCodeInputFeature.State(
                invitationCode: "ABCD1234",
                trainerName: "민수 트레이너",
                view_invitationCodeStatus: .valid,
                view_isNextButtonEnabled: true,
                view_navigationType: .existingUser
            )
        ) {
            TraineeInvitationCodeInputFeature()
        }

        await store.send(.view(.tapNavBarBackButton)) {
            $0.view_popUp = .dropAlert
            $0.view_isPopupPresented = true
        }
    }
}

struct StubTraineeUseCase: TraineeUseCase {
    var validateInvitationCodeInputResult: (String) -> InvitationCodeValidationResult = { _ in
        InvitationCodeValidationResult(
            invitationCodeState: .empty,
            isVerifyButtonEnabled: false,
            isNextButtonEnabled: false
        )
    }

    var validateTrainingInfoResult: (String, String, String) -> TrainingInfoValidationResult = { _, _, _ in
        TrainingInfoValidationResult(
            startDateState: .valid,
            currentCountState: .valid,
            totalCountState: .valid,
            isNextButtonEnabled: true
        )
    }

    var makeConnectTrainerRequestHandler: (String, String, String, String) -> PostConnectTrainerEntity? = {
        invitationCode,
        startDate,
        currentCount,
        totalCount in
        PostConnectTrainerEntity(
            invitationCode: invitationCode,
            startDate: startDate,
            totalPtCount: Int(totalCount) ?? 0,
            finishedPtCount: Int(currentCount) ?? 0
        )
    }

    var verifyTrainerInvitationCodeHandler: @Sendable (String) async throws -> InvitationCodeVerificationResult = { _ in
        InvitationCodeVerificationResult(
            invitationCodeState: .invalid,
            trainerName: nil,
            isNextButtonEnabled: false
        )
    }

    var connectTrainerHandler: @Sendable (PostConnectTrainerEntity) async throws -> ConnectionInfoEntity = { _ in
        ConnectionInfoEntity(
            trainerName: "민수 트레이너",
            traineeName: "영희",
            trainerProfileImageUrl: "",
            traineeProfileImageUrl: ""
        )
    }

    var postTraineeDietRecordHandler: @Sendable (PostTraineeDietRecordEntity, Data?) async throws -> Void = { _, _ in }

    func validateInvitationCode(_ code: String) -> Bool { true }

    func validateInvitationCodeInput(_ code: String) -> InvitationCodeValidationResult {
        validateInvitationCodeInputResult(code)
    }

    func validateStartDate(_ startDate: String) -> Bool { true }

    func validatePtCount(_ count: String) -> Bool { true }

    func validateTrainingInfo(
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> TrainingInfoValidationResult {
        validateTrainingInfoResult(startDate, currentCount, totalCount)
    }

    func makeConnectTrainerRequest(
        invitationCode: String,
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> PostConnectTrainerEntity? {
        makeConnectTrainerRequestHandler(invitationCode, startDate, currentCount, totalCount)
    }

    func verifyTrainerInvitationCode(_ code: String) async throws -> InvitationCodeVerificationResult {
        try await verifyTrainerInvitationCodeHandler(code)
    }

    func connectTrainer(_ entity: PostConnectTrainerEntity) async throws -> ConnectionInfoEntity {
        try await connectTrainerHandler(entity)
    }

    func postTraineeDietRecord(_ entity: PostTraineeDietRecordEntity, imgData: Data?) async throws {
        try await postTraineeDietRecordHandler(entity, imgData)
    }

    func getActiveDateList(startDate: String, endDate: String) async throws -> [Date] { [] }

    func getActiveDateDetail(date: String) async throws -> TraineeActiveDateDetailEntity {
        TraineeActiveDateDetailEntity(
            date: date,
            sessionInfo: nil,
            records: []
        )
    }

    func getDietRecordDetail(dietId: Int) async throws -> RecordListItemEntity {
        RecordListItemEntity(
            id: dietId,
            type: nil,
            date: nil,
            title: "",
            hasFeedBack: false,
            imageUrl: nil
        )
    }
}

private enum TestError: Error {
    case forcedFailure
}

extension TraineeInvitationCodeInputFeature.RoutingScreen: @retroactive Equatable {
    public static func == (
        lhs: TraineeInvitationCodeInputFeature.RoutingScreen,
        rhs: TraineeInvitationCodeInputFeature.RoutingScreen
    ) -> Bool {
        switch (lhs, rhs) {
        case (.traineeHome, .traineeHome):
            return true
        case (
            .trainingInfoInput(
                trainerName: let lhsTrainerName,
                invitationCode: let lhsInvitationCode
            ),
            .trainingInfoInput(
                trainerName: let rhsTrainerName,
                invitationCode: let rhsInvitationCode
            )
        ):
            return lhsTrainerName == rhsTrainerName
                && lhsInvitationCode == rhsInvitationCode
        default:
            return false
        }
    }
}

extension TraineeInvitationCodeInputFeature.Action.View: @retroactive Equatable {
    public static func == (
        lhs: TraineeInvitationCodeInputFeature.Action.View,
        rhs: TraineeInvitationCodeInputFeature.Action.View
    ) -> Bool {
        switch (lhs, rhs) {
        case (.binding(let lhsBinding), .binding(let rhsBinding)):
            return lhsBinding == rhsBinding
        case (.tapVerifyButton, .tapVerifyButton):
            return true
        case (.tapNextButton, .tapNextButton):
            return true
        case (.setFocus(let lhsFocused), .setFocus(let rhsFocused)):
            return lhsFocused == rhsFocused
        case (.tapNavBarSkipButton, .tapNavBarSkipButton):
            return true
        case (.tapNavBarBackButton, .tapNavBarBackButton):
            return true
        case (.tapPopUpSecondaryButton(let lhsPopUp), .tapPopUpSecondaryButton(let rhsPopUp)):
            return lhsPopUp == rhsPopUp
        case (.tapPopUpPrimaryButton(let lhsPopUp), .tapPopUpPrimaryButton(let rhsPopUp)):
            return lhsPopUp == rhsPopUp
        default:
            return false
        }
    }
}

extension TraineeInvitationCodeInputFeature.Action.APIAction: @retroactive Equatable {
    public static func == (
        lhs: TraineeInvitationCodeInputFeature.Action.APIAction,
        rhs: TraineeInvitationCodeInputFeature.Action.APIAction
    ) -> Bool {
        switch (lhs, rhs) {
        case (.verifyInvitationCode(let lhsCode), .verifyInvitationCode(let rhsCode)):
            return lhsCode == rhsCode
        case (.applyVerificationResult(let lhsResult), .applyVerificationResult(let rhsResult)):
            return lhsResult == rhsResult
        case (.applyVerificationFailure, .applyVerificationFailure):
            return true
        default:
            return false
        }
    }
}

extension TraineeInvitationCodeInputFeature.Action: @retroactive Equatable {
    public static func == (
        lhs: TraineeInvitationCodeInputFeature.Action,
        rhs: TraineeInvitationCodeInputFeature.Action
    ) -> Bool {
        switch (lhs, rhs) {
        case (.view(let lhsView), .view(let rhsView)):
            return lhsView == rhsView
        case (.api(let lhsAPI), .api(let rhsAPI)):
            return lhsAPI == rhsAPI
        case (.setNavigating(let lhsRoute), .setNavigating(let rhsRoute)):
            return lhsRoute == rhsRoute
        default:
            return false
        }
    }
}
