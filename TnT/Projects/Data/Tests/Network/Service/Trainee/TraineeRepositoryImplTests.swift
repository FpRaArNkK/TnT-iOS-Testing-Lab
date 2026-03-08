//
//  TraineeRepositoryImplTests.swift
//  DataTests
//
//  Created by 박민서 on 11/22/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain

final class TraineeRepositoryImplTests: XCTestCase {
    func test_getActiveDateList_usesCalendarPathAndStartEndParameters() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            activeDateListResultData: Data("""
            {
              "ptLessonDates": ["2025-01-17", "2025-01-20"]
            }
            """.utf8)
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: NullTraineeDomainCacheStore()
        )

        let result: [Date] = try await sut.getActiveDateList(
            startDate: "2025-01-01",
            endDate: "2025-01-31"
        )

        XCTAssertEqual(result.map { $0.toString(format: .yyyyMMdd) }, ["2025-01-17", "2025-01-20"])
        XCTAssertEqual(networkService.requestedPaths, ["/lessons/calendar"])
        XCTAssertEqual(networkService.lastParameters?["startDate"] as? String, "2025-01-01")
        XCTAssertEqual(networkService.lastParameters?["endDate"] as? String, "2025-01-31")
    }

    func test_postConnectTrainer_usesConnectTrainerPath() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            connectTrainerResultData: Data("""
            {
              "trainerName": "민수 트레이너",
              "traineeName": "영희",
              "trainerProfileImageUrl": "https://example.com/trainer.png",
              "traineeProfileImageUrl": "https://example.com/trainee.png"
            }
            """.utf8)
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: NullTraineeDomainCacheStore()
        )

        let result: ConnectionInfoEntity = try await sut.postConnectTrainer(
            PostConnectTrainerEntity(
                invitationCode: "ABCD1234",
                startDate: "2025-01-17",
                totalPtCount: 10,
                finishedPtCount: 4
            )
        )

        XCTAssertEqual(result.trainerName, "민수 트레이너")
        XCTAssertEqual(result.traineeName, "영희")
        XCTAssertEqual(result.trainerProfileImageUrl?.absoluteString, "https://example.com/trainer.png")
        XCTAssertEqual(result.traineeProfileImageUrl?.absoluteString, "https://example.com/trainee.png")
        XCTAssertEqual(networkService.requestedPaths, ["/connect-trainer"])
    }

    func test_getActiveDateDetail_returnsAggregateEntity() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            activeDateDetailResultData: Data("""
            {
              "date": "2025-01-17",
              "ptInfo": {
                "trainerName": "민수 트레이너",
                "trainerProfileImage": "https://example.com/trainer.png",
                "session": 4,
                "lessonStart": "2025-01-17T09:00:00Z",
                "lessonEnd": "2025-01-17T10:00:00Z"
              },
              "diets": [
                {
                  "dietId": 3,
                  "date": "2025-01-17T08:00:00Z",
                  "dietImageUrl": "https://example.com/breakfast.png",
                  "dietType": "BREAKFAST",
                  "memo": "오트밀"
                }
              ]
            }
            """.utf8)
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: NullTraineeDomainCacheStore()
        )

        let result: TraineeActiveDateDetailEntity = try await sut.getActiveDateDetail(date: "2025-01-17")

        XCTAssertEqual(result.date, "2025-01-17")
        XCTAssertEqual(result.sessionInfo?.trainerName, "민수 트레이너")
        XCTAssertEqual(result.sessionInfo?.currentCount, 4)
        XCTAssertEqual(result.records.count, 1)
        XCTAssertEqual(result.records.first?.title, "오트밀")
        XCTAssertEqual(networkService.requestedPaths, ["/calendar/2025-01-17"])
    }

    func test_getDietRecordDetail_returnsRecordEntity() async throws {
        let networkService: FakeTraineeNetworkService = FakeTraineeNetworkService(
            dietRecordDetailResultData: Data("""
            {
              "dietId": 9,
              "date": "2025-01-17T12:30:00Z",
              "dietImageUrl": "https://example.com/lunch.png",
              "dietType": "LUNCH",
              "memo": "샐러드"
            }
            """.utf8)
        )
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(
            networkService: networkService,
            cacheStore: NullTraineeDomainCacheStore()
        )

        let result: RecordListItemEntity = try await sut.getDietRecordDetail(dietId: 9)

        XCTAssertEqual(result.id, 9)
        XCTAssertEqual(result.title, "샐러드")
        XCTAssertEqual(result.imageUrl, "https://example.com/lunch.png")
        XCTAssertEqual(networkService.requestedPaths, ["/diets/9"])
    }
}

final class FakeTraineeNetworkService: NetworkServing {
    private let activeDateListResultData: Data
    private let connectTrainerResultData: Data
    private let activeDateDetailResultData: Data
    private let dietRecordDetailResultData: Data
    private let throwingPaths: Set<String>
    private let throwingError: Error?
    private(set) var requestedPaths: [String] = []
    private(set) var lastParameters: [String: Any]?
    private(set) var lastJSONBody: [String: Any]?
    private(set) var lastMultipartFiles: [MultipartFile] = []

    init(
        activeDateListResultData: Data = Data("""
        {
          "ptLessonDates": []
        }
        """.utf8),
        connectTrainerResultData: Data = Data("""
        {
          "trainerName": "",
          "traineeName": "",
          "trainerProfileImageUrl": "",
          "traineeProfileImageUrl": ""
        }
        """.utf8),
        activeDateDetailResultData: Data = Data("""
        {
          "date": "2025-01-17",
          "ptInfo": null,
          "diets": []
        }
        """.utf8),
        dietRecordDetailResultData: Data = Data("""
        {
          "dietId": 0,
          "date": "2025-01-17T00:00:00Z",
          "dietImageUrl": null,
          "dietType": "",
          "memo": ""
        }
        """.utf8),
        throwingPaths: Set<String> = [],
        throwingError: Error? = nil
    ) {
        self.activeDateListResultData = activeDateListResultData
        self.connectTrainerResultData = connectTrainerResultData
        self.activeDateDetailResultData = activeDateDetailResultData
        self.dietRecordDetailResultData = dietRecordDetailResultData
        self.throwingPaths = throwingPaths
        self.throwingError = throwingError
    }

    func request<T>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T where T: Decodable {
        requestedPaths.append(target.path)
        lastJSONBody = nil
        lastMultipartFiles = []

        switch target.task {
        case .requestParameters(let parameters, _):
            lastParameters = parameters
        case .requestJSONEncodable(let encodable):
            lastParameters = nil
            let data: Data = try JSONEncoder().encode(encodable)
            lastJSONBody = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        case .uploadMultipart(let jsons, let files, _):
            lastParameters = nil
            lastMultipartFiles = files
            if let json = jsons.first?.json {
                let data: Data = try JSONEncoder().encode(json)
                lastJSONBody = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            }
        default:
            lastParameters = nil
        }

        if throwingPaths.contains(target.path) {
            throw throwingError ?? FakeTraineeNetworkError.requestedFailure
        }

        let decoder: JSONDecoder = JSONDecoder(setting: .defaultSetting)

        if decodingType == GetActiveDateListResDTO.self {
            return try decoder.decode(decodingType, from: activeDateListResultData)
        }

        if decodingType == PostConnectTrainerResponseDTO.self {
            return try decoder.decode(decodingType, from: connectTrainerResultData)
        }

        if decodingType == GetActiveDateDetailResDTO.self {
            return try decoder.decode(decodingType, from: activeDateDetailResultData)
        }

        if decodingType == DietResDTO.self {
            return try decoder.decode(decodingType, from: dietRecordDetailResultData)
        }

        if decodingType == EmptyResponse.self,
           let response: T = EmptyResponse() as? T {
            return response
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}

private enum FakeTraineeNetworkError: Error {
    case requestedFailure
}

private actor NullTraineeDomainCacheStore: TraineeDomainCacheStoring {
    func loadActiveDateList(
        namespace: String,
        startDate: String,
        endDate: String,
        maxAge: TimeInterval?
    ) async throws -> [Date]? {
        nil
    }

    func saveActiveDateList(
        _ dates: [Date],
        namespace: String,
        startDate: String,
        endDate: String
    ) async throws { }

    func loadActiveDateDetail(
        namespace: String,
        date: String,
        maxAge: TimeInterval?
    ) async throws -> TraineeActiveDateDetailEntity? {
        nil
    }

    func saveActiveDateDetail(
        _ entity: TraineeActiveDateDetailEntity,
        namespace: String,
        date: String
    ) async throws { }

    func loadDietRecordDetail(
        namespace: String,
        dietId: Int,
        maxAge: TimeInterval?
    ) async throws -> RecordListItemEntity? {
        nil
    }

    func saveDietRecordDetail(
        _ entity: RecordListItemEntity,
        namespace: String,
        dietId: Int
    ) async throws { }

    func clear(namespace: String) async throws { }
}
