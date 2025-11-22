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
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(networkService: networkService)

        let result: GetActiveDateListResDTO = try await sut.getActiveDateList(
            startDate: "2025-01-01",
            endDate: "2025-01-31"
        )

        XCTAssertEqual(result.ptLessonDates, ["2025-01-17", "2025-01-20"])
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
        let sut: TraineeRepositoryImpl = TraineeRepositoryImpl(networkService: networkService)

        let result: PostConnectTrainerResDTO = try await sut.postConnectTrainer(
            .init(
                invitationCode: "ABCD1234",
                startDate: "2025-01-17",
                totalPtCount: 10,
                finishedPtCount: 4
            )
        )

        XCTAssertEqual(result.trainerName, "민수 트레이너")
        XCTAssertEqual(result.traineeName, "영희")
        XCTAssertEqual(networkService.requestedPaths, ["/connect-trainer"])
    }
}

private final class FakeTraineeNetworkService: NetworkServing {
    private let activeDateListResultData: Data
    private let connectTrainerResultData: Data
    private(set) var requestedPaths: [String] = []
    private(set) var lastParameters: [String: Any]?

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
        """.utf8)
    ) {
        self.activeDateListResultData = activeDateListResultData
        self.connectTrainerResultData = connectTrainerResultData
    }

    func request<T>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T where T: Decodable {
        requestedPaths.append(target.path)

        switch target.task {
        case .requestParameters(let parameters, _):
            lastParameters = parameters
        default:
            lastParameters = nil
        }

        let decoder: JSONDecoder = JSONDecoder(setting: .defaultSetting)

        if decodingType == GetActiveDateListResDTO.self {
            return try decoder.decode(decodingType, from: activeDateListResultData)
        }

        if decodingType == PostConnectTrainerResDTO.self {
            return try decoder.decode(decodingType, from: connectTrainerResultData)
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
