//
//  RepositoryStubs.swift
//  DomainTests
//
//  Created by 박민서 on 10/18/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
@testable import Domain

struct StubUserRepository: UserRepository {
    func getSessionCheck() async throws -> SessionCheckEntity {
        fatalError("Not used in validation tests")
    }

    func getSessionCheckOutcome() async -> SessionCheckOutcome {
        fatalError("Not used in validation tests")
    }

    func performSessionCacheMaintenance() async throws {
        fatalError("Not used in validation tests")
    }

    func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity {
        fatalError("Not used in validation tests")
    }

    func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity {
        fatalError("Not used in validation tests")
    }

    func postLogout() async throws {
        fatalError("Not used in validation tests")
    }

    func postWithdrawal() async throws {
        fatalError("Not used in validation tests")
    }

    func clearSessionCaches() async throws {
        fatalError("Not used in validation tests")
    }

    func getMyPageInfo() async throws -> UserMyPageEntity {
        fatalError("Not used in validation tests")
    }

    func putMyInfo(_ entity: EditUserInfoEntity) async throws {
        fatalError("Not used in validation tests")
    }
}

struct StubTrainerRepository: TrainerRepository {
    var verifyInvitationCodeResult: InvitationCodeVerificationEntity = .init(
        isVerified: false,
        trainerName: nil
    )

    func getVerifyInvitationCode(code: String) async throws -> InvitationCodeVerificationEntity {
        verifyInvitationCodeResult
    }

    func getTheFirstInvitationCode() async throws -> String {
        fatalError("Not used in validation tests")
    }

    func getReissuanceInvitationCode() async throws -> String {
        fatalError("Not used in validation tests")
    }

    func getDateSessionList(date: String) async throws -> GetDateSessionListEntity {
        fatalError("Not used in validation tests")
    }

    func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity] {
        fatalError("Not used in validation tests")
    }

    func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity {
        fatalError("Not used in validation tests")
    }

    func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        fatalError("Not used in validation tests")
    }

    func postLesson(_ entity: PostLessonEntity) async throws {
        fatalError("Not used in validation tests")
    }

    func putCompleteLesson(lessonId: Int) async throws {
        fatalError("Not used in validation tests")
    }
}

struct StubTraineeRepository: TraineeRepository {
    func postConnectTrainer(_ entity: PostConnectTrainerEntity) async throws -> ConnectionInfoEntity {
        fatalError("Not used in validation tests")
    }

    func postTraineeDietRecord(_ entity: PostTraineeDietRecordEntity, imgData: Data?) async throws {
        fatalError("Not used in validation tests")
    }

    func getActiveDateList(startDate: String, endDate: String) async throws -> [Date] {
        fatalError("Not used in validation tests")
    }

    func getActiveDateDetail(date: String) async throws -> TraineeActiveDateDetailEntity {
        fatalError("Not used in validation tests")
    }

    func getDietRecordDetail(dietId: Int) async throws -> RecordListItemEntity {
        fatalError("Not used in validation tests")
    }
}
