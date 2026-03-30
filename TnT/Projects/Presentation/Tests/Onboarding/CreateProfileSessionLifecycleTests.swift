//
//  CreateProfileSessionLifecycleTests.swift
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
final class CreateProfileSessionLifecycleTests: XCTestCase {
    func test_signUp_purgesImageCacheBeforeSavingSession() async {
        let events = LockIsolated<[String]>([])
        let store = makeStore(events: events)

        await store.send(.api(.postSignUp(fcmToken: "fcm")))
        await store.finish()

        XCTAssertEqual(events.value, ["sign-up", "image", "session"])
    }

    func test_signUp_exposesPurgeFailureAndRetryResumesWithoutRepeatingSignUp() async {
        let events = LockIsolated<[String]>([])
        let attempts = LockIsolated(0)
        let store = makeStore(events: events) {
            events.withValue { $0.append("image") }
            let attempt = attempts.withValue {
                $0 += 1
                return $0
            }
            if attempt == 1 { throw CreateProfileLifecycleTestError.imagePurgeFailed }
        }

        await store.send(.api(.postSignUp(fcmToken: "fcm")))
        await store.receive(\.signUpCompleted)
        await store.receive(\.imageCachePurgeFailed) {
            $0.pendingImageCachePurgeRetry = self.response
        }
        await store.finish()

        XCTAssertEqual(events.value, ["sign-up", "image"])
        XCTAssertNotNil(store.state.pendingImageCachePurgeRetry)

        await store.send(.view(.tapNextButton))
        await store.receive(\.retryImageCachePurge)
        await store.receive(\.imageCachePurgeSucceeded) {
            $0.pendingImageCachePurgeRetry = nil
        }
        await store.receive(\.sessionSaveSucceeded) {
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["sign-up", "image", "image", "session"])
        XCTAssertNil(store.state.pendingImageCachePurgeRetry)
    }

    func test_signUp_ignoresSecondTapWhileRemoteMutationIsInFlight() async {
        let events = LockIsolated<[String]>([])
        let gate = CreateProfileLifecycleGate()
        let response = response
        let store = makeStore(
            events: events,
            postSignUp: { _ in
                events.withValue { $0.append("sign-up") }
                await gate.wait()
                return response
            }
        )

        await store.send(.view(.tapNextButton)) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.api.getFCMToken)
        await store.receive(\.api.postSignUp)
        await store.send(.view(.tapNextButton))

        XCTAssertEqual(events.value, ["fcm", "sign-up"])

        await gate.open()
        await store.receive(\.signUpCompleted)
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.sessionSaveSucceeded) {
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["fcm", "sign-up", "image", "session"])
        XCTAssertFalse(store.state.sessionTransitionInFlight)
    }

    func test_signUp_blocksNavigationAndRetriesOnlySessionSave_whenSessionSaveFails() async {
        let events = LockIsolated<[String]>([])
        let attempts = LockIsolated(0)
        let store = makeStore(
            events: events,
            saveSession: { _ in
                events.withValue { $0.append("session") }
                let attempt = attempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 { throw CreateProfileLifecycleTestError.sessionSaveFailed }
            }
        )

        await store.send(.api(.postSignUp(fcmToken: "fcm")))
        await store.receive(\.signUpCompleted)
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.sessionSaveFailed) {
            $0.pendingSessionSaveRetry = self.response
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["sign-up", "image", "session"])
        XCTAssertNotNil(store.state.pendingSessionSaveRetry)

        await store.send(.view(.tapNextButton)) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.retrySessionSave)
        await store.receive(\.sessionSaveSucceeded) {
            $0.pendingSessionSaveRetry = nil
            $0.sessionTransitionInFlight = false
        }
        await store.finish()

        XCTAssertEqual(events.value, ["sign-up", "image", "session", "session"])
        XCTAssertNil(store.state.pendingSessionSaveRetry)
    }

    func test_signUp_doesNotSaveOrNavigate_whenSessionIdIsWhitespace() async {
        let events = LockIsolated<[String]>([])
        let invalidResponse = PostSignUpResEntity(
            memberType: "TRAINER",
            sessionId: "  \n ",
            name: "테스트",
            profileImageUrl: nil
        )
        let store = makeStore(
            events: events,
            postSignUp: { _ in
                events.withValue { $0.append("sign-up") }
                return invalidResponse
            }
        )

        await store.send(.api(.postSignUp(fcmToken: "fcm")))
        await store.receive(\.signUpCompleted)
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.sessionTransitionFailed)
        await store.finish()

        XCTAssertEqual(events.value, ["sign-up", "image"])
        XCTAssertFalse(store.state.sessionTransitionInFlight)
    }
}

private extension CreateProfileSessionLifecycleTests {
    var response: PostSignUpResEntity {
        .init(
            memberType: "TRAINER",
            sessionId: "session-B",
            name: "테스트",
            profileImageUrl: nil
        )
    }

    func makeStore(
        events: LockIsolated<[String]>,
        purge: (@Sendable () async throws -> Void)? = nil,
        postSignUp: (@Sendable (PostSignUpEntity) async throws -> PostSignUpResEntity)? = nil,
        saveSession: (@Sendable (String) throws -> Void)? = nil
    ) -> TestStoreOf<CreateProfileFeature> {
        let store = TestStore(
            initialState: CreateProfileFeature.State(
                signUpEntity: Shared(value: .init(memberType: .trainer)),
                userType: .trainer
            )
        ) {
            CreateProfileFeature()
        } withDependencies: {
            $0.userUseCase = DefaultUserUseCase(
                userRepostiory: CreateProfileLifecycleUserRepository { entity in
                    if let postSignUp {
                        return try await postSignUp(entity)
                    }
                    events.withValue { $0.append("sign-up") }
                    return .init(
                        memberType: "TRAINER",
                        sessionId: "session-B",
                        name: "테스트",
                        profileImageUrl: nil
                    )
                }
            )
            $0.socialLogInUseCase = SocialLoginUseCase(
                socialLoginRepository: CreateProfileLifecycleSocialRepository(events: events)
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

private struct CreateProfileLifecycleSocialRepository: SocialLoginRepository {
    let events: LockIsolated<[String]>

    func appleLogin() async -> SocialLoginCredentialEntity? { nil }
    func kakaoLogin() async -> SocialLoginCredentialEntity? { nil }

    func getFCMToken() async throws -> String {
        events.withValue { $0.append("fcm") }
        return "fcm"
    }
}

private struct CreateProfileLifecycleUserRepository: UserRepository {
    let postSignUpHandler: @Sendable (PostSignUpEntity) async throws -> PostSignUpResEntity

    func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity {
        try await postSignUpHandler(entity)
    }

    func performSessionCacheMaintenance() async throws { fatalError("Unused") }
    func clearSessionCaches() async throws { fatalError("Unused") }
    func getSessionCheck() async throws -> SessionCheckEntity { fatalError("Unused") }
    func getSessionCheckOutcome() async -> SessionCheckOutcome { fatalError("Unused") }
    func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity { fatalError("Unused") }
    func postLogout() async throws { fatalError("Unused") }
    func postWithdrawal() async throws { fatalError("Unused") }
    func getMyPageInfo() async throws -> UserMyPageEntity { fatalError("Unused") }
    func putMyInfo(_ entity: EditUserInfoEntity) async throws { fatalError("Unused") }
}

private enum CreateProfileLifecycleTestError: Error {
    case imagePurgeFailed
    case sessionSaveFailed
}

private actor CreateProfileLifecycleGate {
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
