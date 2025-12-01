//
//  TraineeTrainingInfoInputFeatureTests.swift
//  PresentationTests
//
//  Created by 박민서 on 12/1/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import DIContainer
import Domain
import XCTest
@testable import Presentation

@MainActor
final class TraineeTrainingInfoInputFeatureTests: XCTestCase {
    func test_setFocus_validatesPreviousField_andUpdatesNextButtonState() async {
        let store: TestStoreOf<TraineeTrainingInfoInputFeature> = TestStore(
            initialState: TraineeTrainingInfoInputFeature.State(
                trainerName: "민수 트레이너",
                startDate: "2025/01/17",
                currentCount: "11",
                totalCount: "10",
                invitationCode: "ABCD1234",
                view_startDateStatus: .filled,
                view_currentCountStatus: .filled,
                view_totalCountStatus: .filled
            )
        ) {
            TraineeTrainingInfoInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                validateTrainingInfoResult: { _, _, _ in
                    TrainingInfoValidationResult(
                        startDateState: .valid,
                        currentCountState: .invalid,
                        totalCountState: .invalid,
                        isNextButtonEnabled: false
                    )
                }
            )
        }

        await store.send(.view(.setFocus(.currentCount, .totalCount))) {
            $0.view_focusField = .totalCount
            $0.view_startDateStatus = .filled
            $0.view_currentCountStatus = .invalid
            $0.view_totalCountStatus = .invalid
            $0.view_isNextButtonEnabled = false
        }
    }

    func test_tapStartDatePickerDoneButton_setsFormattedDate_andClearsFocus() async {
        let selectedDate: Date = Date(timeIntervalSince1970: 1_737_072_000)
        let store: TestStoreOf<TraineeTrainingInfoInputFeature> = TestStore(
            initialState: TraineeTrainingInfoInputFeature.State(
                trainerName: "민수 트레이너",
                currentCount: "4",
                totalCount: "10",
                invitationCode: "ABCD1234"
            )
        ) {
            TraineeTrainingInfoInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                validateTrainingInfoResult: { startDate, currentCount, totalCount in
                    TrainingInfoValidationResult(
                        startDateState: startDate.isEmpty ? .empty : .valid,
                        currentCountState: currentCount.isEmpty ? .empty : .valid,
                        totalCountState: totalCount.isEmpty ? .empty : .valid,
                        isNextButtonEnabled: !startDate.isEmpty && !currentCount.isEmpty && !totalCount.isEmpty
                    )
                }
            )
        }

        await store.send(.view(.tapStartDateTextField)) {
            $0.view_isDatePickerPresented = true
        }
        await store.receive(.view(.setFocus(nil, .startDate))) {
            $0.view_focusField = .startDate
        }
        await store.send(.view(.tapStartDatePickerDoneButton(selectedDate))) {
            $0.view_isDatePickerPresented = false
            $0.startDate = "2025/01/17"
            $0.view_startDateStatus = .filled
        }
        await store.receive(.view(.setFocus(.startDate, nil))) {
            $0.view_focusField = nil
            $0.view_currentCountStatus = .filled
            $0.view_totalCountStatus = .filled
            $0.view_isNextButtonEnabled = true
        }
    }

    func test_verifyInvitationCode_routesToConnectionComplete_whenRequestAndConnectSucceed() async {
        let store: TestStoreOf<TraineeTrainingInfoInputFeature> = TestStore(
            initialState: TraineeTrainingInfoInputFeature.State(
                trainerName: "민수 트레이너",
                startDate: "2025/01/17",
                currentCount: "4",
                totalCount: "10",
                invitationCode: "ABCD1234",
                view_startDateStatus: .filled,
                view_currentCountStatus: .filled,
                view_totalCountStatus: .filled,
                view_isNextButtonEnabled: true
            )
        ) {
            TraineeTrainingInfoInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                connectTrainerHandler: { _ in
                    ConnectionInfoEntity(
                        trainerName: "민수 트레이너",
                        traineeName: "영희",
                        trainerProfileImageUrl: "https://example.com/trainer.png",
                        traineeProfileImageUrl: "https://example.com/trainee.png"
                    )
                }
            )
        }

        await store.send(.view(.tapNextButton))
        await store.receive(.api(.verifyInvitationCode(code: "ABCD1234")))
        await store.receive(
            .setNavigating(
                .connectionComplete(
                    trainerName: "민수 트레이너",
                    traineeName: "영희",
                    trainerImageUrl: "https://example.com/trainer.png",
                    traineeImageUrl: "https://example.com/trainee.png"
                )
            )
        )
    }

    func test_verifyInvitationCode_doesNothing_whenRequestCannotBeBuilt() async {
        let store: TestStoreOf<TraineeTrainingInfoInputFeature> = TestStore(
            initialState: TraineeTrainingInfoInputFeature.State(
                trainerName: "민수 트레이너",
                startDate: "2025/01/17",
                currentCount: "네 번",
                totalCount: "10",
                invitationCode: "ABCD1234"
            )
        ) {
            TraineeTrainingInfoInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                makeConnectTrainerRequestHandler: { _, _, _, _ in nil }
            )
        }

        await store.send(.api(.verifyInvitationCode(code: "ABCD1234")))
    }

    func test_verifyInvitationCode_keepsStateAndSkipsNavigation_whenConnectTrainerThrows() async {
        let store: TestStoreOf<TraineeTrainingInfoInputFeature> = TestStore(
            initialState: TraineeTrainingInfoInputFeature.State(
                trainerName: "민수 트레이너",
                startDate: "2025/01/17",
                currentCount: "4",
                totalCount: "10",
                invitationCode: "ABCD1234",
                view_startDateStatus: .filled,
                view_currentCountStatus: .filled,
                view_totalCountStatus: .filled,
                view_isNextButtonEnabled: true
            )
        ) {
            TraineeTrainingInfoInputFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                connectTrainerHandler: { _ in
                    throw NSError(domain: "TraineeTrainingInfoInputFeatureTests", code: 1)
                }
            )
        }

        await store.send(.api(.verifyInvitationCode(code: "ABCD1234")))
        await store.finish()
    }
}

extension TraineeTrainingInfoInputFeature.RoutingScreen: @retroactive Equatable {
    public static func == (
        lhs: TraineeTrainingInfoInputFeature.RoutingScreen,
        rhs: TraineeTrainingInfoInputFeature.RoutingScreen
    ) -> Bool {
        switch (lhs, rhs) {
        case (
            .connectionComplete(
                trainerName: let lhsTrainerName,
                traineeName: let lhsTraineeName,
                trainerImageUrl: let lhsTrainerImageURL,
                traineeImageUrl: let lhsTraineeImageURL
            ),
            .connectionComplete(
                trainerName: let rhsTrainerName,
                traineeName: let rhsTraineeName,
                trainerImageUrl: let rhsTrainerImageURL,
                traineeImageUrl: let rhsTraineeImageURL
            )
        ):
            return lhsTrainerName == rhsTrainerName
                && lhsTraineeName == rhsTraineeName
                && lhsTrainerImageURL == rhsTrainerImageURL
                && lhsTraineeImageURL == rhsTraineeImageURL
        }
    }
}

extension TraineeTrainingInfoInputFeature.Action.View: @retroactive Equatable {
    public static func == (
        lhs: TraineeTrainingInfoInputFeature.Action.View,
        rhs: TraineeTrainingInfoInputFeature.Action.View
    ) -> Bool {
        switch (lhs, rhs) {
        case (.binding(let lhsBinding), .binding(let rhsBinding)):
            return lhsBinding == rhsBinding
        case (.tapStartDateTextField, .tapStartDateTextField):
            return true
        case (.tapStartDatePickerDoneButton(let lhsDate), .tapStartDatePickerDoneButton(let rhsDate)):
            return lhsDate == rhsDate
        case (.tapNextButton, .tapNextButton):
            return true
        case (.setFocus(let lhsOldFocus, let lhsNewFocus), .setFocus(let rhsOldFocus, let rhsNewFocus)):
            return lhsOldFocus == rhsOldFocus && lhsNewFocus == rhsNewFocus
        default:
            return false
        }
    }
}

extension TraineeTrainingInfoInputFeature.Action.APIAction: @retroactive Equatable {
    public static func == (
        lhs: TraineeTrainingInfoInputFeature.Action.APIAction,
        rhs: TraineeTrainingInfoInputFeature.Action.APIAction
    ) -> Bool {
        switch (lhs, rhs) {
        case (.verifyInvitationCode(let lhsCode), .verifyInvitationCode(let rhsCode)):
            return lhsCode == rhsCode
        }
    }
}

extension TraineeTrainingInfoInputFeature.Action: @retroactive Equatable {
    public static func == (
        lhs: TraineeTrainingInfoInputFeature.Action,
        rhs: TraineeTrainingInfoInputFeature.Action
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
