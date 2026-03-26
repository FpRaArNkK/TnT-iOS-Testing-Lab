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

        let result: InvitationCodeVerificationEntity = try await sut.getVerifyInvitationCode(code: "ABCD1234")

        XCTAssertEqual(result.isVerified, true)
        XCTAssertEqual(result.trainerName, "민수 트레이너")
        XCTAssertEqual(networkService.requestedPaths, ["/invitation-code/verify/ABCD1234"])
    }

    func test_getVerifyInvitationCode_doesNotExposeAlphabeticCodeInObservationPath() {
        let attributes: [String: String] = NetworkObservationEventFactory.requestAttributes(
            target: TrainerTargetType.getVerifyInvitationCode(code: "ALPHAONLY"),
            requestURL: URL(string: "https://example.com/trainers/invitation-code/verify/ALPHAONLY"),
            measurementContext: nil
        )

        XCTAssertEqual(attributes["url.path_template"], "/trainers/invitation-code/verify/{code}")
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

        let result: String = try await sut.getTheFirstInvitationCode()

        XCTAssertEqual(result, "ABCD1234")
        XCTAssertEqual(networkService.requestedPaths, ["/invitation-code"])
    }

    func test_getReissuanceInvitationCode_returnsInvitationCodeString() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService(
            reissuanceInvitationCodeResultData: Data("""
            {
              "invitationCode": "ZZZZ9999"
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        let result: String = try await sut.getReissuanceInvitationCode()

        XCTAssertEqual(result, "ZZZZ9999")
        XCTAssertEqual(networkService.requestedPaths, ["/invitation-code/reissue"])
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

    func test_getConnectedTraineeInfo_returnsAggregateEntity() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService(
            connectedTraineeInfoResultData: Data("""
            {
              "trainer": {
                "trainerName": "민수 트레이너",
                "trainerProfileImageUrl": "https://example.com/trainer.png"
              },
              "trainee": {
                "traineeName": "영희",
                "traineeProfileImageUrl": "https://example.com/trainee-detail.png",
                "age": 27,
                "height": 165.0,
                "weight": 54.5,
                "ptGoal": "근력 향상",
                "cautionNote": "허리 주의"
              }
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        let result: ConnectedTraineeInfoEntity = try await sut.getConnectedTraineeInfo(trainerId: 1, traineeId: 2)

        XCTAssertEqual(result.connectionInfo.trainerName, "민수 트레이너")
        XCTAssertEqual(result.connectionInfo.traineeName, "영희")
        XCTAssertEqual(result.connectionInfo.trainerProfileImageUrl?.absoluteString, "https://example.com/trainer.png")
        XCTAssertEqual(result.connectionInfo.traineeProfileImageUrl?.absoluteString, "https://example.com/trainee-detail.png")
        XCTAssertEqual(result.traineeProfile.traineeName, "영희")
        XCTAssertEqual(result.traineeProfile.imageUrl, "https://example.com/trainee-detail.png")
        XCTAssertEqual(result.traineeProfile.age, 27)
        XCTAssertEqual(result.traineeProfile.height, 165.0)
        XCTAssertEqual(result.traineeProfile.weight, 54.5)
        XCTAssertEqual(result.traineeProfile.ptGoal, "근력 향상")
        XCTAssertEqual(result.traineeProfile.cautionNote, "허리 주의")
        XCTAssertEqual(networkService.requestedPaths, ["/first-connected-trainee"])
        XCTAssertEqual(networkService.lastParameters?["trainerId"] as? Int64, 1)
        XCTAssertEqual(networkService.lastParameters?["traineeId"] as? Int64, 2)
    }

    func test_getMonthlyLessonList_returnsDailyLessonEntities() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService(
            monthlyLessonListResultData: Data("""
            {
              "calendarPtLessonCounts": [
                {
                  "date": "2025-11-21",
                  "count": 2
                }
              ]
            }
            """.utf8)
        )
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        let result: [DailyLessonCountEntity] = try await sut.getMonthlyLessonList(year: 2025, month: 11)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.count, 2)
        XCTAssertEqual(result.first?.date.toString(format: .yyyyMMdd), "2025-11-21")
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
        XCTAssertEqual(networkService.lastParameters?["year"] as? Int, 2025)
        XCTAssertEqual(networkService.lastParameters?["month"] as? Int, 11)
    }

    func test_postLesson_usesLessonsPathAndEncodesEntityPayload() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        try await sut.postLesson(
            .init(
                start: "2025-01-17T10:00:00Z",
                end: "2025-01-17T11:00:00Z",
                traineeId: 7
            )
        )

        XCTAssertEqual(networkService.requestedPaths, ["lessons"])
        XCTAssertEqual(networkService.lastJSONBody?["start"] as? String, "2025-01-17T10:00:00Z")
        XCTAssertEqual(networkService.lastJSONBody?["end"] as? String, "2025-01-17T11:00:00Z")
        XCTAssertEqual(networkService.lastJSONBody?["traineeId"] as? Int, 7)
    }

    func test_completeLesson_acceptsEmptyMutationAck() async throws {
        let networkService: FakeTrainerNetworkService = FakeTrainerNetworkService()
        let sut: TrainerRepositoryImpl = TrainerRepositoryImpl(networkService: networkService)

        try await sut.putCompleteLesson(lessonId: 42)

        XCTAssertEqual(networkService.requestedPaths, ["lessons/42/complete"])
    }
}

private final class FakeTrainerNetworkService: NetworkServing {
    private let verifyInvitationCodeResultData: Data
    private let firstInvitationCodeResultData: Data
    private let reissuanceInvitationCodeResultData: Data
    private let dateSessionListResultData: Data
    private let monthlyLessonListResultData: Data
    private let activeTraineesListResultData: Data
    private let connectedTraineeInfoResultData: Data
    private(set) var requestedPaths: [String] = []
    private(set) var lastJSONBody: [String: Any]?
    private(set) var lastParameters: [String: Any]?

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
        reissuanceInvitationCodeResultData: Data = Data("""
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
        monthlyLessonListResultData: Data = Data("""
        {
          "calendarPtLessonCounts": []
        }
        """.utf8),
        activeTraineesListResultData: Data = Data("""
        {
          "trainees": []
        }
        """.utf8),
        connectedTraineeInfoResultData: Data = Data("""
        {
          "trainer": {
            "trainerName": "",
            "trainerProfileImageUrl": ""
          },
          "trainee": {
            "traineeName": "",
            "traineeProfileImageUrl": "",
            "age": null,
            "height": null,
            "weight": null,
            "ptGoal": null,
            "cautionNote": null
          }
        }
        """.utf8)
    ) {
        self.verifyInvitationCodeResultData = verifyInvitationCodeResultData
        self.firstInvitationCodeResultData = firstInvitationCodeResultData
        self.reissuanceInvitationCodeResultData = reissuanceInvitationCodeResultData
        self.dateSessionListResultData = dateSessionListResultData
        self.monthlyLessonListResultData = monthlyLessonListResultData
        self.activeTraineesListResultData = activeTraineesListResultData
        self.connectedTraineeInfoResultData = connectedTraineeInfoResultData
    }

    func request<T>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T where T: Decodable {
        requestedPaths.append(target.path)
        lastJSONBody = nil
        lastParameters = nil

        switch target.task {
        case .requestJSONEncodable(let encodable):
            let data: Data = try JSONEncoder().encode(encodable)
            lastJSONBody = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        case .requestParameters(let parameters, _):
            lastParameters = parameters
        default:
            break
        }

        let decoder: JSONDecoder = JSONDecoder(setting: .defaultSetting)

        if decodingType == GetVerifyInvitationCodeResDTO.self {
            return try decoder.decode(decodingType, from: verifyInvitationCodeResultData)
        }

        if decodingType == InvitationCodeResponseDTO.self {
            switch target.path {
            case "/invitation-code":
                return try decoder.decode(decodingType, from: firstInvitationCodeResultData)
            case "/invitation-code/reissue":
                return try decoder.decode(decodingType, from: reissuanceInvitationCodeResultData)
            default:
                break
            }
        }

        if decodingType == GetMonthlyLessonListResDTO.self {
            return try decoder.decode(decodingType, from: monthlyLessonListResultData)
        }

        if decodingType == GetDateSessionListDTO.self {
            return try decoder.decode(decodingType, from: dateSessionListResultData)
        }

        if decodingType == GetActiveTraineesListResDTO.self {
            return try decoder.decode(decodingType, from: activeTraineesListResultData)
        }

        if decodingType == GetConnectedTraineeInfoResponseDTO.self {
            return try decoder.decode(decodingType, from: connectedTraineeInfoResultData)
        }

        if decodingType == EmptyResponse.self,
           let response: T = EmptyResponse() as? T {
            return response
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
