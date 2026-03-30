//
//  LoginSessionLifecycleTests.swift
//  PresentationTests
//
//  Created by 박민서 on 3/30/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import DIContainer
import Domain
import XCTest
@testable import Presentation

@MainActor
final class LoginSessionLifecycleTests: XCTestCase {
    func test_login_purgesImageCacheBeforeSavingSession() async {
        let events = LockIsolated<[String]>([])
        let store = makeStore(events: events)

        await store.send(.api(.postSocialLogin(entity: request)))
        await store.finish()

        XCTAssertEqual(events.value, ["login", "image", "session"])
    }

    func test_login_exposesPurgeFailureAndRetryResumesWithoutRepeatingLogin() async {
        let events = LockIsolated<[String]>([])
        let attempts = LockIsolated(0)
        let store = makeStore(events: events) {
            events.withValue { $0.append("image") }
            let attempt = attempts.withValue {
                $0 += 1
                return $0
            }
            if attempt == 1 { throw LoginLifecycleTestError.imagePurgeFailed }
        }

        await store.send(.api(.postSocialLogin(entity: request)))
        await store.receive(\.socialLoginCompleted)
        await store.receive(\.imageCachePurgeFailed) {
            $0.pendingImageCachePurgeRetry = self.response
        }
        await store.finish()

        XCTAssertEqual(events.value, ["login", "image"])
        XCTAssertNotNil(store.state.pendingImageCachePurgeRetry)

        await store.send(.view(.tappedKakaoLogin))
        await store.receive(\.retryImageCachePurge)
        await store.receive(\.imageCachePurgeSucceeded) {
            $0.pendingImageCachePurgeRetry = nil
        }
        await store.receive(\.sessionSaveSucceeded) {
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["login", "image", "image", "session"])
        XCTAssertNil(store.state.pendingImageCachePurgeRetry)
    }

    func test_login_ignoresSecondTapWhileRemoteMutationIsInFlight() async {
        let events = LockIsolated<[String]>([])
        let gate = LoginLifecycleGate()
        let response = response
        let store = makeStore(
            events: events,
            postSocialLogin: { _ in
                events.withValue { $0.append("login") }
                await gate.wait()
                return response
            }
        )

        await store.send(.view(.tappedKakaoLogin)) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.api.insertFCMToken)
        await store.receive(\.api.postSocialLogin)
        await store.send(.view(.tappedKakaoLogin))

        XCTAssertEqual(events.value, ["kakao", "fcm", "login"])

        await gate.open()
        await store.receive(\.socialLoginCompleted)
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.sessionSaveSucceeded) {
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["kakao", "fcm", "login", "image", "session"])
        XCTAssertFalse(store.state.sessionTransitionInFlight)
    }

    func test_login_blocksNavigationAndRetriesOnlySessionSave_whenSessionSaveFails() async {
        let events = LockIsolated<[String]>([])
        let attempts = LockIsolated(0)
        let store = makeStore(
            events: events,
            saveSession: { _ in
                events.withValue { $0.append("session") }
                let attempt: Int = attempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 { throw LoginLifecycleTestError.sessionSaveFailed }
            }
        )

        await store.send(.api(.postSocialLogin(entity: request)))
        await store.receive(\.socialLoginCompleted)
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.sessionSaveFailed) {
            $0.pendingSessionSaveRetry = self.response
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["login", "image", "session"])
        XCTAssertNotNil(store.state.pendingSessionSaveRetry)

        await store.send(.view(.tappedKakaoLogin)) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.retrySessionSave)
        await store.receive(\.sessionSaveSucceeded) {
            $0.pendingSessionSaveRetry = nil
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["login", "image", "session", "session"])
        XCTAssertNil(store.state.pendingSessionSaveRetry)
    }

    func test_login_doesNotPersistOrNavigate_whenRegisteredResponseHasNoSessionId() async {
        let events = LockIsolated<[String]>([])
        let response = PostSocialLoginResEntity(
            sessionId: nil,
            socialId: "social-id",
            socialEmail: nil,
            socialType: "KAKAO",
            isSignUp: true,
            memberType: .trainer
        )
        let store = makeStore(
            events: events,
            postSocialLogin: { _ in
                events.withValue { $0.append("login") }
                return response
            }
        )

        await store.send(.api(.postSocialLogin(entity: request)))
        await store.receive(\.socialLoginCompleted)
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.sessionTransitionFailed) {
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["login", "image"])
        XCTAssertNil(store.state.pendingSessionSaveRetry)
    }
}

private extension LoginSessionLifecycleTests {
    var request: PostSocialEntity {
        .init(socialType: .kakao, fcmToken: "fcm")
    }

    var response: PostSocialLoginResEntity {
        .init(
            sessionId: "session-B",
            socialId: "social-id",
            socialEmail: nil,
            socialType: "KAKAO",
            isSignUp: true,
            memberType: .trainer
        )
    }

    func makeStore(
        events: LockIsolated<[String]>,
        purge: (@Sendable () async throws -> Void)? = nil,
        postSocialLogin: (@Sendable (PostSocialEntity) async throws -> PostSocialLoginResEntity)? = nil,
        saveSession: (@Sendable (String) throws -> Void)? = nil
    ) -> TestStoreOf<LoginFeature> {
        let store = TestStore(
            initialState: LoginFeature.State(signUpEntity: Shared(value: .init()))
        ) {
            LoginFeature()
        } withDependencies: {
            $0.userUseCase = DefaultUserUseCase(
                userRepostiory: LoginLifecycleUserRepository { entity in
                    if let postSocialLogin {
                        return try await postSocialLogin(entity)
                    }
                    events.withValue { $0.append("login") }
                    return .init(
                        sessionId: "session-B",
                        socialId: "social-id",
                        socialEmail: nil,
                        socialType: "KAKAO",
                        isSignUp: true,
                        memberType: .trainer
                    )
                }
            )
            $0.socialLogInUseCase = SocialLoginUseCase(
                socialLoginRepository: LoginLifecycleSocialRepository(events: events)
            )
            $0.pushTokenStorageClient = .init(
                read: { "fcm" },
                save: { _ in }
            )
            $0.sessionStorageClient = .init(
                readSessionId: { nil },
                saveSessionId: { sessionId in
                    if let saveSession {
                        try saveSession(sessionId)
                    } else {
                        events.withValue { $0.append("session") }
                    }
                },
                deleteSessionId: {}
            )
            $0.remoteImageCacheClient = .init {
                if let purge {
                    try await purge()
                } else {
                    events.withValue { $0.append("image") }
                }
            }
        }
        store.exhaustivity = .off
        return store
    }
}

private struct LoginLifecycleSocialRepository: SocialLoginRepository {
    let events: LockIsolated<[String]>

    func appleLogin() async -> SocialLoginCredentialEntity? {
        events.withValue { $0.append("apple") }
        return .init(idToken: "id-token")
    }

    func kakaoLogin() async -> SocialLoginCredentialEntity? {
        events.withValue { $0.append("kakao") }
        return .init(accessToken: "access-token")
    }

    func getFCMToken() async throws -> String {
        events.withValue { $0.append("fcm") }
        return "fcm"
    }
}

private struct LoginLifecycleUserRepository: UserRepository {
    let postSocialLoginHandler: @Sendable (PostSocialEntity) async throws -> PostSocialLoginResEntity

    func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity {
        try await postSocialLoginHandler(entity)
    }

    func performSessionCacheMaintenance() async throws { fatalError("Unused") }
    func clearSessionCaches() async throws { fatalError("Unused") }
    func getSessionCheck() async throws -> SessionCheckEntity { fatalError("Unused") }
    func getSessionCheckOutcome() async -> SessionCheckOutcome { fatalError("Unused") }
    func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity { fatalError("Unused") }
    func postLogout() async throws { fatalError("Unused") }
    func postWithdrawal() async throws { fatalError("Unused") }
    func getMyPageInfo() async throws -> UserMyPageEntity { fatalError("Unused") }
    func putMyInfo(_ entity: EditUserInfoEntity) async throws { fatalError("Unused") }
}

private enum LoginLifecycleTestError: Error {
    case imagePurgeFailed
    case sessionSaveFailed
}

private actor LoginLifecycleGate {
    private var isOpen = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuations.append($0) }
    }

    func open() {
        isOpen = true
        continuations.forEach { $0.resume() }
        continuations.removeAll()
    }
}
