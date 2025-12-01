//
//  TrainerAddPTSessionFeatureTests.swift
//  PresentationTests
//
//  Created by 박민서 on 12/1/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import Domain
import XCTest
@testable import Presentation

@MainActor
final class TrainerAddPTSessionFeatureTests: XCTestCase {
    func test_registerPTSession_keepsStateAndSkipsSuccessPopup_whenPostLessonThrows() async {
        let startTime: Date = Date(timeIntervalSince1970: 1_737_072_000)
        let endTime: Date = Calendar.current.date(byAdding: .minute, value: 50, to: startTime)!
        let store: TestStoreOf<TrainerAddPTSessionFeature> = TestStore(
            initialState: TrainerAddPTSessionFeature.State(
                trainee: .init(id: 7, name: "영희"),
                ptDate: startTime,
                startTime: startTime,
                endTime: endTime,
                view_traineeStatus: .filled,
                view_ptDateStatus: .filled,
                view_startTimeStatus: .filled,
                view_endTimeStatus: .filled,
                view_isSubmitButtonEnabled: true
            )
        ) {
            TrainerAddPTSessionFeature()
        } withDependencies: {
            $0.trainerUseCase = StubTrainerUseCase(
                postLessonHandler: { _ in
                    throw TestError.forcedFailure
                }
            )
        }

        await store.send(.api(.registerPTSession))
        await store.finish()
    }
}

private struct StubTrainerUseCase: TrainerUseCase {
    var getActiveTraineesListHandler: @Sendable () async throws -> GetActiveTraineesListResEntity = {
        .init(trainees: [])
    }
    var postLessonHandler: @Sendable (PostLessonEntity) async throws -> Void = { _ in }

    func getVerifyInvitationCode(code: String) async throws -> InvitationCodeVerificationEntity {
        .init(isVerified: false, trainerName: nil)
    }

    func getTheFirstInvitationCode() async throws -> String { "" }
    func getReissuanceInvitationCode() async throws -> String { "" }

    func getDateSessionList(date: String) async throws -> GetDateSessionListEntity {
        .init(count: 0, date: date, lessons: [])
    }

    func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity {
        .init(
            connectionInfo: .init(
                trainerName: "",
                traineeName: "",
                trainerProfileImageUrl: "",
                traineeProfileImageUrl: ""
            ),
            traineeProfile: .init(
                traineeName: "",
                imageUrl: "",
                age: 0,
                height: 0,
                weight: 0,
                ptGoal: "",
                cautionNote: nil
            )
        )
    }

    func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity] { [] }

    func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        try await getActiveTraineesListHandler()
    }

    func postLesson(_ entity: PostLessonEntity) async throws {
        try await postLessonHandler(entity)
    }

    func putCompleteLesson(lessonId: Int) async throws {}
}

private enum TestError: Error {
    case forcedFailure
}
