//
//  TrainerMypageSessionLifecycleTests.swift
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
final class TrainerMypageSessionLifecycleTests: XCTestCase {
    func test_logout_purgesImageCacheBeforeDeletingSession() async {
        let events = LockIsolated<[String]>([])
        let store = makeStore(
            events: events,
            initialPopUp: .logout,
            postLogout: { events.withValue { $0.append("logout") } }
        )

        await store.send(.api(.logout))
        await store.finish()

        XCTAssertEqual(events.value, ["logout", "domain", "image", "session"])
    }

    func test_withdrawal_purgesImageCacheBeforeDeletingSession() async {
        let events = LockIsolated<[String]>([])
        let store = makeStore(
            events: events,
            initialPopUp: .withdraw,
            postWithdrawal: { events.withValue { $0.append("withdraw") } }
        )

        await store.send(.api(.withdraw))
        await store.finish()

        XCTAssertEqual(events.value, ["withdraw", "domain", "image", "session"])
    }

    func test_logout_retriesOnlyDomainCacheClearAfterRemoteMutationSucceeds() async {
        let events = LockIsolated<[String]>([])
        let attempts = LockIsolated(0)
        let store = makeStore(
            events: events,
            initialPopUp: .logout,
            postLogout: { events.withValue { $0.append("logout") } },
            clearDomainCache: {
                events.withValue { $0.append("domain") }
                let attempt = attempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 { throw TrainerMypageLifecycleTestError.domainCacheClearFailed }
            }
        )

        await store.send(.api(.logout))
        await store.receive(\.sessionTerminationCompleted)
        await store.receive(\.domainCacheClearFailed) {
            $0.pendingDomainCacheClearRetry = .logout
            $0.sessionTransitionInFlight = false
        }

        XCTAssertEqual(events.value, ["logout", "domain"])

        await store.send(.view(.tapPopUpPrimaryButton(popUp: .logout))) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.retryDomainCacheClear)
        await store.receive(\.domainCacheClearSucceeded) {
            $0.pendingDomainCacheClearRetry = nil
        }
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.setPopUpStatus) {
            $0.view_popUp = .logoutCompleted
            $0.view_isPopUpPresented = true
        }
        await store.finish()

        XCTAssertEqual(events.value, ["logout", "domain", "domain", "image", "session"])
        XCTAssertNil(store.state.pendingDomainCacheClearRetry)
        XCTAssertEqual(store.state.view_popUp, .logoutCompleted)
    }

    func test_logout_failureRemainsInPopupAndPrimaryRetryDoesNotRepeatRemoteMutation() async {
        let events = LockIsolated<[String]>([])
        let attempts = LockIsolated(0)
        let store = makeStore(
            events: events,
            initialPopUp: .logout,
            postLogout: { events.withValue { $0.append("logout") } },
            purge: {
                events.withValue { $0.append("image") }
                let attempt = attempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 { throw TrainerMypageLifecycleTestError.imagePurgeFailed }
            }
        )

        await store.send(.api(.logout))
        await store.receive(\.sessionTerminationCompleted)
        await store.receive(\.domainCacheClearSucceeded)
        await store.receive(\.imageCachePurgeFailed) {
            $0.pendingImageCachePurgeRetry = .logout
        }
        await store.finish()

        XCTAssertEqual(events.value, ["logout", "domain", "image"])
        XCTAssertEqual(store.state.pendingImageCachePurgeRetry, .logout)
        XCTAssertEqual(store.state.view_popUp, .logout)

        await store.send(.view(.tapPopUpPrimaryButton(popUp: .logout)))
        await store.receive(\.retryImageCachePurge)
        await store.receive(\.imageCachePurgeSucceeded) {
            $0.pendingImageCachePurgeRetry = nil
        }
        await store.receive(\.setPopUpStatus) {
            $0.view_popUp = .logoutCompleted
            $0.view_isPopUpPresented = true
        }
        await store.finish()

        XCTAssertEqual(events.value, ["logout", "domain", "image", "image", "session"])
        XCTAssertNil(store.state.pendingImageCachePurgeRetry)
        XCTAssertEqual(store.state.view_popUp, .logoutCompleted)
    }

    func test_logout_retriesOnlyLocalSessionDeletionAfterFailure() async {
        let events = LockIsolated<[String]>([])
        let deletionAttempts = LockIsolated(0)
        let store = makeStore(
            events: events,
            initialPopUp: .logout,
            postLogout: { events.withValue { $0.append("logout") } },
            deleteSession: {
                events.withValue { $0.append("session") }
                let attempt = deletionAttempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 { throw TrainerMypageLifecycleTestError.sessionDeletionFailed }
            }
        )

        await store.send(.view(.tapPopUpPrimaryButton(popUp: .logout))) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.api.logout)
        await store.receive(\.sessionTerminationCompleted)
        await store.receive(\.domainCacheClearSucceeded)
        await store.receive(\.imageCachePurgeSucceeded)
        await store.receive(\.deleteStoredSession)
        await store.receive(\.storedSessionDeletionFailed) {
            $0.pendingSessionDeletionRetry = .logout
            $0.sessionTransitionInFlight = false
        }

        XCTAssertEqual(events.value, ["logout", "domain", "image", "session"])
        XCTAssertEqual(store.state.pendingSessionDeletionRetry, .logout)
        XCTAssertFalse(store.state.sessionTransitionInFlight)

        await store.send(.view(.tapPopUpPrimaryButton(popUp: .logout))) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.retryStoredSessionDeletion)
        await store.receive(\.deleteStoredSession)
        await store.receive(\.storedSessionDeletionSucceeded) {
            $0.pendingSessionDeletionRetry = nil
            $0.sessionTransitionInFlight = false
        }
        await store.receive(\.setPopUpStatus) {
            $0.view_popUp = .logoutCompleted
            $0.view_isPopUpPresented = true
        }
        await store.finish()

        XCTAssertEqual(events.value, ["logout", "domain", "image", "session", "session"])
        XCTAssertEqual(store.state.view_popUp, .logoutCompleted)
        XCTAssertNil(store.state.pendingSessionDeletionRetry)
    }

    func test_logout_ignoresSecondPrimaryTapWhileRemoteMutationIsInFlight() async {
        let events = LockIsolated<[String]>([])
        let gate = TrainerMypageLifecycleGate()
        let store = makeStore(
            events: events,
            initialPopUp: .logout,
            postLogout: {
                events.withValue { $0.append("logout") }
                await gate.wait()
            }
        )

        await store.send(.view(.tapPopUpPrimaryButton(popUp: .logout))) {
            $0.sessionTransitionInFlight = true
        }
        await store.receive(\.api.logout)
        await store.send(.view(.tapPopUpPrimaryButton(popUp: .logout)))

        XCTAssertEqual(events.value, ["logout"])

        await gate.open()
        await store.finish()

        XCTAssertEqual(events.value, ["logout", "domain", "image", "session"])
    }
}

private extension TrainerMypageSessionLifecycleTests {
    func makeStore(
        events: LockIsolated<[String]>,
        initialPopUp: TrainerMypageFeature.PopUp,
        postLogout: @escaping @Sendable () async throws -> Void = {},
        postWithdrawal: @escaping @Sendable () async throws -> Void = {},
        clearDomainCache: (@Sendable () async throws -> Void)? = nil,
        purge: (@Sendable () async throws -> Void)? = nil,
        deleteSession: (@Sendable () throws -> Void)? = nil
    ) -> TestStoreOf<TrainerMypageFeature> {
        let store = TestStore(
            initialState: TrainerMypageFeature.State(
                view_popUp: initialPopUp,
                view_isPopUpPresented: true
            )
        ) {
            TrainerMypageFeature()
        } withDependencies: {
            $0.userUseCase = DefaultUserUseCase(
                userRepostiory: TrainerMypageLifecycleUserRepository(
                    postLogoutHandler: postLogout,
                    postWithdrawalHandler: postWithdrawal,
                    clearSessionCachesHandler: {
                        if let clearDomainCache {
                            try await clearDomainCache()
                        } else {
                            events.withValue { $0.append("domain") }
                        }
                    }
                )
            )
            $0.sessionStorageClient = .init(
                readSessionId: { "session-A" },
                saveSessionId: { _ in },
                deleteSessionId: {
                    if let deleteSession {
                        try deleteSession()
                    } else {
                        events.withValue { $0.append("session") }
                    }
                }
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

private struct TrainerMypageLifecycleUserRepository: UserRepository {
    let postLogoutHandler: @Sendable () async throws -> Void
    let postWithdrawalHandler: @Sendable () async throws -> Void
    let clearSessionCachesHandler: @Sendable () async throws -> Void

    func postLogout() async throws { try await postLogoutHandler() }
    func postWithdrawal() async throws { try await postWithdrawalHandler() }
    func performSessionCacheMaintenance() async throws { fatalError("Unused") }
    func clearSessionCaches() async throws { try await clearSessionCachesHandler() }
    func getSessionCheck() async throws -> SessionCheckEntity { fatalError("Unused") }
    func getSessionCheckOutcome() async -> SessionCheckOutcome { fatalError("Unused") }
    func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity { fatalError("Unused") }
    func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity { fatalError("Unused") }
    func getMyPageInfo() async throws -> UserMyPageEntity { fatalError("Unused") }
    func putMyInfo(_ entity: EditUserInfoEntity) async throws { fatalError("Unused") }
}

private enum TrainerMypageLifecycleTestError: Error {
    case domainCacheClearFailed
    case imagePurgeFailed
    case sessionDeletionFailed
}

private actor TrainerMypageLifecycleGate {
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
