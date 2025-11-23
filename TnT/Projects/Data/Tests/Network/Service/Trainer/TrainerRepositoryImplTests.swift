//
//  TrainerRepositoryImplTests.swift
//  DataTests
//
//  Created by 박민서 on 11/22/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain

final class TrainerRepositoryImplTests: XCTestCase {
    func test_getVerifyInvitationCode_usesVerifyPathWithCode() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService(
            verifyInvitationCodeResultData: Data("""
            {
              "isVerified": true,
              "trainerName": "민수 트레이너"
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        let result: GetVerifyInvitationCodeResDTO = try await sut.getVerifyInvitationCode(code: "ABCD1234")

        XCTAssertEqual(result.isVerified, true)
        XCTAssertEqual(result.trainerName, "민수 트레이너")
        XCTAssertEqual(networkService.requestedPaths, ["/invitation-code/verify/ABCD1234"])
    }

    func test_getTheFirstInvitationCode_usesInvitationCodePath() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService(
            firstInvitationCodeResultData: Data("""
            {
              "invitationCode": "ABCD1234"
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        let result: GetTheFirstInvitationCodeDTO = try await sut.getTheFirstInvitationCode()

        XCTAssertEqual(result.invitationCode, "ABCD1234")
        XCTAssertEqual(networkService.requestedPaths, ["/invitation-code"])
    }

    func test_getDateSessionList_returnsEntityAndFormatsTimes() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService(
            dateSessionListResultData: Data("""
            {
              "count": 1,
              "date": "2026-04-08",
              "lessons": [
                {
                  "ptLessonId": "lesson-1",
                  "traineeId": "trainee-1",
                  "traineeName": "홍길동",
                  "traineeProfileImageUrl": "https://example.com/profile.png",
                  "session": 3,
                  "startTime": "2026-04-08T09:00:00Z",
                  "endTime": "2026-04-08T10:00:00Z",
                  "isCompleted": false
                }
              ]
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        let result: GetDateSessionListEntity = try await sut.getDateSessionList(date: "2026-04-08")

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.date, "2026-04-08")
        XCTAssertEqual(result.lessons.count, 1)
        XCTAssertEqual(result.lessons.first?.ptLessonId, "lesson-1")
        XCTAssertEqual(result.lessons.first?.traineeName, "홍길동")
        XCTAssertEqual(result.lessons.first?.startTime, "오전 09:00")
        XCTAssertEqual(result.lessons.first?.endTime, "오전 10:00")
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/2026-04-08"])
    }

    func test_getActiveTraineesList_returnsEntityList() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService(
            activeTraineesListResultData: Data("""
            {
              "trainees": [
                {
                  "id": 7,
                  "name": "김철수",
                  "profileImageUrl": "https://example.com/trainee.png",
                  "finishedPtCount": 5,
                  "totalPtCount": 20,
                  "memo": "무릎 주의",
                  "ptGoals": ["체력 향상", "체중 감량"]
                }
              ]
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        let result: GetActiveTraineesListResEntity = try await sut.getActiveTraineesList()

        XCTAssertEqual(result.trainees.count, 1)
        XCTAssertEqual(result.trainees.first?.id, 7)
        XCTAssertEqual(result.trainees.first?.name, "김철수")
        XCTAssertEqual(result.trainees.first?.profileImageUrl, "https://example.com/trainee.png")
        XCTAssertEqual(result.trainees.first?.finishedPtCount, 5)
        XCTAssertEqual(result.trainees.first?.totalPtCount, 20)
        XCTAssertEqual(result.trainees.first?.memo, "무릎 주의")
        XCTAssertEqual(result.trainees.first?.ptGoals, ["체력 향상", "체중 감량"])
        XCTAssertEqual(networkService.requestedPaths, ["/active-trainees"])
    }
}

private final class FakeTrainerNetworkService: NetworkServing {
    private let verifyInvitationCodeResultData: Data
    private let firstInvitationCodeResultData: Data
    private let dateSessionListResultData: Data
    private let activeTraineesListResultData: Data
    private(set) var requestedPaths: [String] = []

    init(
        verifyInvitationCodeResultData: Data = Data("""
        {
          "isVerified": false,
          "trainerName": null
        }
        """.utf8),
        firstInvitationCodeResultData: Data = Data("""
        {
          "invitationCode": ""
        }
        """.utf8),
        dateSessionListResultData: Data = Data("""
        {
          "count": 0,
          "date": "2026-04-08",
          "lessons": []
        }
        """.utf8),
        activeTraineesListResultData: Data = Data("""
        {
          "trainees": []
        }
        """.utf8)
    ) {
        self.verifyInvitationCodeResultData = verifyInvitationCodeResultData
        self.firstInvitationCodeResultData = firstInvitationCodeResultData
        self.dateSessionListResultData = dateSessionListResultData
        self.activeTraineesListResultData = activeTraineesListResultData
    }

    func request<T>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T where T: Decodable {
        requestedPaths.append(target.path)

        let decoder: JSONDecoder = JSONDecoder(setting: .defaultSetting)

        if decodingType == GetVerifyInvitationCodeResDTO.self {
            return try decoder.decode(decodingType, from: verifyInvitationCodeResultData)
        }

        if decodingType == GetTheFirstInvitationCodeDTO.self {
            return try decoder.decode(decodingType, from: firstInvitationCodeResultData)
        }

        if decodingType == GetDateSessionListDTO.self {
            return try decoder.decode(decodingType, from: dateSessionListResultData)
        }

        if decodingType == GetActiveTraineesListResDTO.self {
            return try decoder.decode(decodingType, from: activeTraineesListResultData)
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
