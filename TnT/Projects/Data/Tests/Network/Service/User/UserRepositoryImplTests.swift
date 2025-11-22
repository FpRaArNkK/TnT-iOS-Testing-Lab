//
//  UserRepositoryImplTests.swift
//  DataTests
//
//  Created by 박민서 on 11/22/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain

final class UserRepositoryImplTests: XCTestCase {
    func test_getSessionCheck_passesTargetAndDecodesResultFromNetworkService() async throws {
        let networkService: FakeNetworkService = FakeNetworkService(
            sessionCheckResult: .init(
                isConnected: true,
                memberType: .trainer
            )
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: GetSessionCheckResDTO = try await sut.getSessionCheck()

        XCTAssertEqual(result.isConnected, true)
        XCTAssertEqual(result.memberType, .trainer)
        XCTAssertEqual(networkService.requestedPaths, ["/check-session"])
    }

    func test_postLogout_usesLogoutTarget() async throws {
        let networkService: FakeNetworkService = FakeNetworkService(
            logoutResult: PostLogoutResDTO(sessionId: "session-123")
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: PostLogoutResDTO = try await sut.postLogout()

        XCTAssertEqual(result.sessionId, "session-123")
        XCTAssertEqual(networkService.requestedPaths, ["/logout"])
    }
}

private final class FakeNetworkService: NetworkServing {
    private let sessionCheckResult: GetSessionCheckResDTO
    private let logoutResult: PostLogoutResDTO
    private(set) var requestedPaths: [String] = []

    init(
        sessionCheckResult: GetSessionCheckResDTO = .init(
            isConnected: false,
            memberType: .unknown
        ),
        logoutResult: PostLogoutResDTO = .init(sessionId: "")
    ) {
        self.sessionCheckResult = sessionCheckResult
        self.logoutResult = logoutResult
    }

    func request<T>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T where T: Decodable {
        requestedPaths.append(target.path)

        if let result: T = sessionCheckResult as? T {
            return result
        }

        if let result: T = logoutResult as? T {
            return result
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
