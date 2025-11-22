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
}

private final class FakeTrainerNetworkService: NetworkServing {
    private let verifyInvitationCodeResultData: Data
    private let firstInvitationCodeResultData: Data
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
        """.utf8)
    ) {
        self.verifyInvitationCodeResultData = verifyInvitationCodeResultData
        self.firstInvitationCodeResultData = firstInvitationCodeResultData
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

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
