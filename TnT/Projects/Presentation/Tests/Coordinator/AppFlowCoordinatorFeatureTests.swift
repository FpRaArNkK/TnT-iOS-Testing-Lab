//
//  AppFlowCoordinatorFeatureTests.swift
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
final class AppFlowCoordinatorFeatureTests: XCTestCase {
    func test_onAppear_startsBootstrapOnlyOnceForRootLifetime() async {
        let events: LockIsolated<[String]> = LockIsolated([])
        let store: TestStoreOf<AppFlowCoordinatorFeature> = makeStore(
            events: events,
            storedSession: nil,
            performSessionCacheMaintenance: {
                events.withValue { $0.append("maintenance") }
            }
        )

        await store.send(.view(.onAppear)) {
            $0.didStartSessionBootstrap = true
        }
        await store.send(.view(.onAppear))
        await store.finish()

        XCTAssertEqual(events.value, ["maintenance"])
        XCTAssertTrue(store.state.didStartSessionBootstrap)
    }

    func test_bootstrapSession_runsCacheMaintenanceWhenStoredSessionIsMissing() async {
        let events: LockIsolated<[String]> = LockIsolated([])
        let store: TestStoreOf<AppFlowCoordinatorFeature> = makeStore(
            events: events,
            storedSession: nil,
            performSessionCacheMaintenance: {
                events.withValue { $0.append("maintenance") }
            }
        )

        await store.send(.bootstrapSession)
        await store.finish()

        XCTAssertEqual(events.value, ["maintenance"])
    }

    func test_applySessionBootstrap_clearsCacheBeforeDeletingExpiredSession() async {
        let events: LockIsolated<[String]> = LockIsolated([])
        let store: TestStoreOf<AppFlowCoordinatorFeature> = makeStore(
            events: events,
            clearSessionCaches: {
                events.withValue { $0.append("cache") }
            }
        )

        await store.send(.applySessionBootstrap(expiredSessionDecision))
        await store.receive(\.sessionCacheClearSucceeded)
        await store.receive(\.view.setSessionExpiredPopup) {
            $0.view_isPopUpPresented = true
        }
        await store.receive(\.updateUserInfo)
        await store.finish()

        XCTAssertEqual(events.value, ["cache", "image", "session"])
        XCTAssertTrue(store.state.view_isPopUpPresented)
        XCTAssertNotNil(store.state.onboardingState)
    }

    func test_applySessionBootstrap_retriesCacheClearBeforeLaterCleanup() async {
        let events: LockIsolated<[String]> = LockIsolated([])
        let clearAttempts: LockIsolated<Int> = LockIsolated(0)
        let store: TestStoreOf<AppFlowCoordinatorFeature> = makeStore(
            events: events,
            clearSessionCaches: {
                events.withValue { $0.append("cache") }
                let attempt: Int = clearAttempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 {
                    throw AppFlowTestError.cacheClearFailed
                }
            }
        )

        await store.send(.applySessionBootstrap(expiredSessionDecision))
        await store.receive(\.sessionCacheClearFailed) {
            $0.pendingDomainCacheClearRetry = self.expiredSessionDecision
            $0.view_isPopUpPresented = true
        }
        await store.finish()

        XCTAssertEqual(events.value, ["cache"])
        XCTAssertEqual(store.state.pendingDomainCacheClearRetry, expiredSessionDecision)

        await store.send(.view(.tapSessionExpiredPopupConfirmButton)) {
            $0.view_isPopUpPresented = false
            $0.didAcknowledgeSessionExpiration = true
        }
        await store.receive(\.retrySessionCacheClear)
        await store.receive(\.sessionCacheClearSucceeded) {
            $0.pendingDomainCacheClearRetry = nil
        }
        await store.receive(\.view.setSessionExpiredPopup) {
            $0.view_isPopUpPresented = false
        }
        await store.receive(\.updateUserInfo)
        await store.finish()

        XCTAssertEqual(events.value, ["cache", "cache", "image", "session"])
        XCTAssertNil(store.state.pendingDomainCacheClearRetry)
    }

    func test_applySessionBootstrap_exposesPurgeFailureAndRetriesWithoutRepeatingCacheClear() async {
        let events: LockIsolated<[String]> = LockIsolated([])
        let purgeAttempts: LockIsolated<Int> = LockIsolated(0)
        let store: TestStoreOf<AppFlowCoordinatorFeature> = makeStore(
            events: events,
            clearSessionCaches: {
                events.withValue { $0.append("cache") }
            },
            purgeImageCache: {
                events.withValue { $0.append("image") }
                let attempt: Int = purgeAttempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 {
                    throw AppFlowTestError.imagePurgeFailed
                }
            }
        )

        await store.send(.applySessionBootstrap(expiredSessionDecision))
        await store.receive(\.sessionCacheClearSucceeded)
        await store.receive(\.imageCachePurgeFailed) {
            $0.pendingImageCachePurgeRetry = self.expiredSessionDecision
            $0.view_isPopUpPresented = true
        }
        await store.finish()

        XCTAssertEqual(events.value, ["cache", "image"])
        XCTAssertEqual(store.state.pendingImageCachePurgeRetry, expiredSessionDecision)
        XCTAssertNil(store.state.pendingStoredSessionDeletionRetry)
        XCTAssertTrue(store.state.view_isPopUpPresented)
        XCTAssertNil(store.state.userType)

        await store.send(.view(.tapSessionExpiredPopupConfirmButton)) {
            $0.view_isPopUpPresented = false
            $0.didAcknowledgeSessionExpiration = true
        }
        await store.receive(\.retryImageCachePurge)
        await store.receive(\.imageCachePurgeSucceeded) {
            $0.pendingImageCachePurgeRetry = nil
        }
        await store.receive(\.view.setSessionExpiredPopup) {
            $0.view_isPopUpPresented = false
        }
        await store.receive(\.updateUserInfo)
        await store.finish()

        XCTAssertEqual(events.value, ["cache", "image", "image", "session"])
        XCTAssertNil(store.state.pendingImageCachePurgeRetry)
        XCTAssertNil(store.state.pendingStoredSessionDeletionRetry)
        XCTAssertFalse(store.state.view_isPopUpPresented)
        XCTAssertFalse(store.state.didAcknowledgeSessionExpiration)
        XCTAssertNotNil(store.state.onboardingState)
    }

    func test_popupConfirm_retriesStoredSessionDeletionWithoutRepeatingEarlierCleanup() async {
        let events: LockIsolated<[String]> = LockIsolated([])
        let deletionAttempts: LockIsolated<Int> = LockIsolated(0)
        let store: TestStoreOf<AppFlowCoordinatorFeature> = makeStore(
            events: events,
            clearSessionCaches: {
                events.withValue { $0.append("cache") }
            },
            deleteStoredSession: {
                events.withValue { $0.append("session") }
                let attempt: Int = deletionAttempts.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 1 {
                    throw AppFlowTestError.sessionDeletionFailed
                }
            }
        )

        await store.send(.applySessionBootstrap(expiredSessionDecision))
        await store.receive(\.sessionCacheClearSucceeded)
        await store.receive(\.storedSessionDeletionFailed) {
            $0.pendingStoredSessionDeletionRetry = self.expiredSessionDecision
            $0.view_isPopUpPresented = true
        }
        await store.finish()

        XCTAssertEqual(events.value, ["cache", "image", "session"])
        XCTAssertNil(store.state.pendingImageCachePurgeRetry)
        XCTAssertEqual(store.state.pendingStoredSessionDeletionRetry, expiredSessionDecision)
        XCTAssertNil(store.state.userType)

        await store.send(.view(.tapSessionExpiredPopupConfirmButton)) {
            $0.view_isPopUpPresented = false
            $0.didAcknowledgeSessionExpiration = true
        }
        await store.receive(\.retryStoredSessionDeletion)
        await store.receive(\.storedSessionDeletionSucceeded) {
            $0.pendingStoredSessionDeletionRetry = nil
        }
        await store.receive(\.view.setSessionExpiredPopup) {
            $0.view_isPopUpPresented = false
        }
        await store.receive(\.updateUserInfo)
        await store.finish()

        XCTAssertEqual(events.value, ["cache", "image", "session", "session"])
        XCTAssertNil(store.state.pendingImageCachePurgeRetry)
        XCTAssertNil(store.state.pendingStoredSessionDeletionRetry)
        XCTAssertFalse(store.state.view_isPopUpPresented)
        XCTAssertFalse(store.state.didAcknowledgeSessionExpiration)
        XCTAssertNotNil(store.state.onboardingState)
    }
}

private extension AppFlowCoordinatorFeatureTests {
    var expiredSessionDecision: SessionBootstrapDecision {
        .init(
            userType: nil,
            isConnected: false,
            shouldDeleteStoredSession: true,
            shouldPresentSessionExpiredPopup: true
        )
    }

    func makeStore(
        events: LockIsolated<[String]>,
        storedSession: String? = "session-A",
        performSessionCacheMaintenance: @escaping @Sendable () async throws -> Void = {},
        clearSessionCaches: @escaping @Sendable () async throws -> Void = {},
        purgeImageCache: (@Sendable () async throws -> Void)? = nil,
        deleteStoredSession: (@Sendable () throws -> Void)? = nil
    ) -> TestStoreOf<AppFlowCoordinatorFeature> {
        let store: TestStoreOf<AppFlowCoordinatorFeature> = TestStore(
            initialState: AppFlowCoordinatorFeature.State()
        ) {
            AppFlowCoordinatorFeature()
        } withDependencies: {
            $0.userUseCase = DefaultUserUseCase(
                userRepostiory: AppFlowUserRepository(
                    performSessionCacheMaintenanceHandler: performSessionCacheMaintenance,
                    clearSessionCachesHandler: clearSessionCaches
                )
            )
            $0.sessionStorageClient = .init(
                readSessionId: { storedSession },
                saveSessionId: { _ in },
                deleteSessionId: {
                    if let deleteStoredSession {
                        try deleteStoredSession()
                    } else {
                        events.withValue { $0.append("session") }
                    }
                }
            )
            $0.remoteImageCacheClient = makeImageCacheClient(
                events: events,
                purgeImageCache: purgeImageCache
            )
        }
        store.exhaustivity = .off
        return store
    }
}

private struct AppFlowUserRepository: UserRepository {
    let performSessionCacheMaintenanceHandler: @Sendable () async throws -> Void
    let clearSessionCachesHandler: @Sendable () async throws -> Void
    func performSessionCacheMaintenance() async throws {
        try await performSessionCacheMaintenanceHandler()
    }

    func clearSessionCaches() async throws {
        try await clearSessionCachesHandler()
    }

    func getSessionCheck() async throws -> SessionCheckEntity { fatalError("Unused") }
    func getSessionCheckOutcome() async -> SessionCheckOutcome { fatalError("Unused") }
    func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity { fatalError("Unused") }
    func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity { fatalError("Unused") }
    func postLogout() async throws { fatalError("Unused") }
    func postWithdrawal() async throws { fatalError("Unused") }
    func getMyPageInfo() async throws -> UserMyPageEntity { fatalError("Unused") }
    func putMyInfo(_ entity: EditUserInfoEntity) async throws { fatalError("Unused") }
}

private enum AppFlowTestError: Error {
    case cacheClearFailed
    case imagePurgeFailed
    case sessionDeletionFailed
}

private func makeImageCacheClient(
    events: LockIsolated<[String]>,
    purgeImageCache: (@Sendable () async throws -> Void)?
) -> RemoteImageCacheClient {
    .init {
        if let purgeImageCache {
            try await purgeImageCache()
        } else {
            events.withValue { $0.append("image") }
        }
    }
}
