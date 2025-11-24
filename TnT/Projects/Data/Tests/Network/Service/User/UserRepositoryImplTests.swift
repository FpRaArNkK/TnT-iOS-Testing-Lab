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
    func test_postSocialLogin_returnsEntityAndUsesLoginPath() async throws {
        let networkService: FakeNetworkService = FakeNetworkService(
            socialLoginResultData: Data("""
            {
              "sessionId": "session-123",
              "socialId": "social-abc",
              "socialEmail": "user@example.com",
              "socialType": "KAKAO",
              "isSignUp": false,
              "memberType": "UNREGISTERED"
            }
            """.utf8)
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: PostSocialLoginResEntity = try await sut.postSocialLogin(
            .init(socialType: "KAKAO", fcmToken: "fcm-token", socialAccessToken: "token", idToken: nil)
        )

        XCTAssertEqual(result.sessionId, "session-123")
        XCTAssertEqual(result.socialId, "social-abc")
        XCTAssertEqual(result.socialEmail, "user@example.com")
        XCTAssertEqual(result.socialType, "KAKAO")
        XCTAssertEqual(result.isSignUp, false)
        XCTAssertEqual(result.memberType, .unregistered)
        XCTAssertEqual(networkService.requestedPaths, ["/login"])
    }

    func test_postSignUp_returnsEntityAndUsesSignUpPath() async throws {
        let networkService: FakeNetworkService = FakeNetworkService(
            signUpResultData: Data("""
            {
              "memberType": "TRAINER",
              "sessionId": "session-signup",
              "name": "홍길동",
              "profileImageUrl": "https://example.com/profile.png"
            }
            """.utf8)
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: PostSignUpResEntity = try await sut.postSignUp(
            .init(
                fcmToken: "token",
                memberType: "TRAINER",
                socialType: "KAKAO",
                socialId: "social-id",
                socialEmail: "user@example.com",
                serviceAgreement: true,
                collectionAgreement: true,
                advertisementAgreement: true,
                name: "홍길동",
                birthday: nil,
                height: nil,
                weight: nil,
                cautionNote: nil,
                goalContents: []
            ),
            profileImage: nil
        )

        XCTAssertEqual(result.memberType, "TRAINER")
        XCTAssertEqual(result.sessionId, "session-signup")
        XCTAssertEqual(result.name, "홍길동")
        XCTAssertEqual(result.profileImageUrl, "https://example.com/profile.png")
        XCTAssertEqual(networkService.requestedPaths, ["/members/sign-up"])
    }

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
    private let socialLoginResultData: Data
    private let signUpResultData: Data
    private(set) var requestedPaths: [String] = []

    init(
        sessionCheckResult: GetSessionCheckResDTO = .init(
            isConnected: false,
            memberType: .unknown
        ),
        logoutResult: PostLogoutResDTO = .init(sessionId: ""),
        socialLoginResultData: Data = Data("""
        {
          "sessionId": null,
          "socialId": null,
          "socialEmail": null,
          "socialType": null,
          "isSignUp": true,
          "memberType": ""
        }
        """.utf8),
        signUpResultData: Data = Data("""
        {
          "memberType": "",
          "sessionId": "",
          "name": "",
          "profileImageUrl": null
        }
        """.utf8)
    ) {
        self.sessionCheckResult = sessionCheckResult
        self.logoutResult = logoutResult
        self.socialLoginResultData = socialLoginResultData
        self.signUpResultData = signUpResultData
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

        let decoder: JSONDecoder = JSONDecoder(setting: .defaultSetting)

        if decodingType == PostSocialLoginResDTO.self {
            return try decoder.decode(decodingType, from: socialLoginResultData)
        }

        if decodingType == PostSignUpResDTO.self {
            return try decoder.decode(decodingType, from: signUpResultData)
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
