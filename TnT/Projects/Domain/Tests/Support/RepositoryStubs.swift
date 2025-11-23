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
    func getSessionCheck() async throws -> GetSessionCheckResDTO {
        fatalError("Not used in validation tests")
    }

    func postSocialLogin(_ reqDTO: PostSocialLoginReqDTO) async throws -> PostSocialLoginResDTO {
        fatalError("Not used in validation tests")
    }

    func postSignUp(_ reqDTO: PostSignUpReqDTO, profileImage: Data?) async throws -> PostSignUpResDTO {
        fatalError("Not used in validation tests")
    }

    func postLogout() async throws -> PostLogoutResDTO {
        fatalError("Not used in validation tests")
    }

    func postWithdrawal() async throws -> PostWithdrawalResDTO {
        fatalError("Not used in validation tests")
    }

    func getMyPageInfo() async throws -> GetMyPageInfoResDTO {
        fatalError("Not used in validation tests")
    }

    func putMyInfo(_ reqDTO: PutMyInfoReqDTO, profileImage: Data?) async throws -> EmptyResponse {
        fatalError("Not used in validation tests")
    }
}

struct StubTrainerRepository: TrainerRepository {
    var verifyInvitationCodeResult: GetVerifyInvitationCodeResDTO = .init(
        isVerified: false,
        trainerName: nil
    )

    func getVerifyInvitationCode(code: String) async throws -> GetVerifyInvitationCodeResDTO {
        verifyInvitationCodeResult
    }

    func getTheFirstInvitationCode() async throws -> GetTheFirstInvitationCodeDTO {
        fatalError("Not used in validation tests")
    }

    func getReissuanceInvitationCode() async throws -> GetReissuanceInvitationCodeDTO {
        fatalError("Not used in validation tests")
    }

    func getDateSessionList(date: String) async throws -> GetDateSessionListEntity {
        fatalError("Not used in validation tests")
    }

    func getMonthlyLessonList(year: Int, month: Int) async throws -> GetMonthlyLessonListResDTO {
        fatalError("Not used in validation tests")
    }

    func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> GetConnectedTraineeInfoResponseDTO {
        fatalError("Not used in validation tests")
    }

    func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        fatalError("Not used in validation tests")
    }

    func postLesson(reqDTO: PostLessonReqDTO) async throws -> PostLessonResDTO {
        fatalError("Not used in validation tests")
    }

    func putCompleteLesson(lessonId: Int) async throws -> PutCompleteLessonResDTO {
        fatalError("Not used in validation tests")
    }
}

struct StubTraineeRepository: TraineeRepository {
    func postConnectTrainer(_ reqDTO: PostConnectTrainerReqDTO) async throws -> PostConnectTrainerResDTO {
        fatalError("Not used in validation tests")
    }

    func postTraineeDietRecord(_ reqDTO: PostTraineeDietRecordReqDTO, imgData: Data?) async throws -> PostTraineeDietRecordResDTO {
        fatalError("Not used in validation tests")
    }

    func getActiveDateList(startDate: String, endDate: String) async throws -> GetActiveDateListResDTO {
        fatalError("Not used in validation tests")
    }

    func getActiveDateDetail(date: String) async throws -> GetActiveDateDetailResDTO {
        fatalError("Not used in validation tests")
    }

    func getDietRecordDetail(dietId: Int) async throws -> GetDietRecordDetailResDTO {
        fatalError("Not used in validation tests")
    }
}
