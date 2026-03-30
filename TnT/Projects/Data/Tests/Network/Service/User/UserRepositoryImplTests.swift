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
            .init(socialType: .kakao, fcmToken: "fcm-token", socialAccessToken: "token", idToken: nil)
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
                memberType: .trainer,
                socialType: .kakao,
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
            )
        )

        XCTAssertEqual(result.memberType, "TRAINER")
        XCTAssertEqual(result.sessionId, "session-signup")
        XCTAssertEqual(result.name, "홍길동")
        XCTAssertEqual(result.profileImageUrl, "https://example.com/profile.png")
        XCTAssertEqual(networkService.requestedPaths, ["/members/sign-up"])
    }

    func test_postSignUp_usesStoredSessionInterceptorWithoutHardcodedAuthorizationHeader() {
        let target: UserTargetType = .postSignUp(
            entity: .init(
                fcmToken: "token",
                memberType: .trainer,
                socialType: .kakao,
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
            )
        )

        XCTAssertEqual(target.headers?["Content-Type"], "multipart/form-data")
        XCTAssertNil(target.headers?["Authorization"])
        XCTAssertTrue(target.interceptors.contains { $0 is AuthTokenInterceptor })
    }

    func test_getSessionCheck_passesTargetAndDecodesResultFromNetworkService() async throws {
        let networkService: FakeNetworkService = FakeNetworkService(
            sessionCheckResultData: Data("""
            {
              "isConnected": true,
              "memberType": "TRAINER"
            }
            """.utf8)
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: SessionCheckEntity = try await sut.getSessionCheck()

        XCTAssertEqual(result.isConnected, true)
        XCTAssertEqual(result.memberType, .trainer)
        XCTAssertEqual(networkService.requestedPaths, ["/check-session"])
    }

    func test_getSessionCheck_fallsBackToUnknown_whenServerReturnsUnexpectedMemberType() async throws {
        let networkService: FakeNetworkService = FakeNetworkService(
            sessionCheckResultData: Data("""
            {
              "isConnected": false,
              "memberType": "SOMETHING_ELSE"
            }
            """.utf8)
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: SessionCheckEntity = try await sut.getSessionCheck()

        XCTAssertEqual(result.isConnected, false)
        XCTAssertEqual(result.memberType, .unknown)
        XCTAssertEqual(networkService.requestedPaths, ["/check-session"])
    }

    func test_getSessionCheckOutcome_returnsInvalidSession_whenSessionCheckThrowsUnauthorized() async {
        let networkService: FakeNetworkService = FakeNetworkService(
            sessionCheckError: NetworkError.unauthorized(message: "세션 만료")
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: SessionCheckOutcome = await sut.getSessionCheckOutcome()

        XCTAssertEqual(result, .invalidSession)
        XCTAssertEqual(networkService.requestedPaths, ["/check-session"])
    }

    func test_getSessionCheckOutcome_returnsTransportFailure_whenSessionCheckThrowsTimeout() async {
        let networkService: FakeNetworkService = FakeNetworkService(
            sessionCheckError: NetworkError.timeout
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: SessionCheckOutcome = await sut.getSessionCheckOutcome()

        XCTAssertEqual(result, .transportFailure)
        XCTAssertEqual(networkService.requestedPaths, ["/check-session"])
    }

    func test_performSessionCacheMaintenance_attemptsEveryCacheAndReturnsFirstFailure() async {
        let networkService: FakeNetworkService = FakeNetworkService()
        let events: SessionMaintenanceEventRecorder = SessionMaintenanceEventRecorder()
        let sessionCacheClient: SessionDomainCacheClient = .init(
            clearUser: { _ in },
            clearTrainer: { _ in },
            clearTrainee: { _ in },
            maintainUser: {
                await events.record("user")
                throw SessionMaintenanceTestError.cleanupFailed
            },
            maintainTrainer: { await events.record("trainer") },
            maintainTrainee: { await events.record("trainee") }
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(
            networkService: networkService,
            sessionCacheClient: sessionCacheClient
        )

        do {
            try await sut.performSessionCacheMaintenance()
            XCTFail("Expected cache maintenance failure")
        } catch {
            XCTAssertTrue(error is SessionMaintenanceTestError)
        }
        let recordedEvents: [String] = await events.events()

        XCTAssertEqual(recordedEvents, ["user", "trainer", "trainee"])
        XCTAssertEqual(networkService.requestedPaths, [])
    }

    func test_getMyPageInfo_returnsAggregateEntity() async throws {
        let networkService: FakeNetworkService = FakeNetworkService(
            myPageInfoResultData: Data("""
            {
              "name": "홍길동",
              "email": "user@example.com",
              "profileImageUrl": "https://example.com/profile.png",
              "memberType": "TRAINEE",
              "socialType": "KAKAO",
              "trainer": null,
              "trainee": {
                "isConnected": true,
                "birthday": "1995-05-15",
                "age": 30,
                "height": 175.0,
                "weight": 70.5,
                "cautionNote": "무릎 주의",
                "ptGoals": ["체중 감량"]
              }
            }
            """.utf8)
        )
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        let result: UserMyPageEntity = try await sut.getMyPageInfo()

        XCTAssertEqual(result.name, "홍길동")
        XCTAssertEqual(result.email, "user@example.com")
        XCTAssertEqual(result.memberType, .trainee)
        XCTAssertEqual(result.trainee?.isConnected, true)
        XCTAssertEqual(result.trainee?.ptGoals, ["체중 감량"])
        XCTAssertEqual(networkService.requestedPaths, ["/members"])
    }

    func test_postLogout_usesLogoutTarget() async throws {
        let networkService: FakeNetworkService = FakeNetworkService()
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        try await sut.postLogout()

        XCTAssertEqual(networkService.requestedPaths, ["/logout"])
    }

    func test_postWithdrawal_acceptsEmptyMutationAck() async throws {
        let networkService: FakeNetworkService = FakeNetworkService()
        let sut: UserRepositoryImpl = UserRepositoryImpl(networkService: networkService)

        try await sut.postWithdrawal()

        XCTAssertEqual(networkService.requestedPaths, ["/members/withdraw"])
    }
}

private actor SessionMaintenanceEventRecorder {
    private var recordedEvents: [String] = []

    func record(_ event: String) {
        recordedEvents.append(event)
    }

    func events() -> [String] {
        recordedEvents
    }
}

private enum SessionMaintenanceTestError: Error {
    case cleanupFailed
}

private final class FakeNetworkService: NetworkServing {
    private let sessionCheckResultData: Data
    private let sessionCheckError: Error?
    private let socialLoginResultData: Data
    private let signUpResultData: Data
    private let myPageInfoResultData: Data
    private(set) var requestedPaths: [String] = []

    init(
        sessionCheckResultData: Data = Data("""
        {
          "isConnected": false,
          "memberType": ""
        }
        """.utf8),
        sessionCheckError: Error? = nil,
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
        """.utf8),
        myPageInfoResultData: Data = Data("""
        {
          "name": "",
          "email": "",
          "profileImageUrl": "",
          "memberType": "",
          "socialType": "",
          "trainer": null,
          "trainee": null
        }
        """.utf8)
    ) {
        self.sessionCheckResultData = sessionCheckResultData
        self.sessionCheckError = sessionCheckError
        self.socialLoginResultData = socialLoginResultData
        self.signUpResultData = signUpResultData
        self.myPageInfoResultData = myPageInfoResultData
    }

    func request<T>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T where T: Decodable {
        requestedPaths.append(target.path)

        if decodingType == EmptyResponse.self,
           let response: T = EmptyResponse() as? T {
            return response
        }

        let decoder: JSONDecoder = JSONDecoder(setting: .defaultSetting)

        if decodingType == GetSessionCheckResDTO.self {
            if let sessionCheckError {
                throw sessionCheckError
            }
            return try decoder.decode(decodingType, from: sessionCheckResultData)
        }

        if decodingType == PostSocialLoginResDTO.self {
            return try decoder.decode(decodingType, from: socialLoginResultData)
        }

        if decodingType == PostSignUpResDTO.self {
            return try decoder.decode(decodingType, from: signUpResultData)
        }

        if decodingType == GetMyPageInfoResDTO.self {
            return try decoder.decode(decodingType, from: myPageInfoResultData)
        }

        fatalError("Unhandled decoding type: \(decodingType)")
    }
}
