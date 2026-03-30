//
//  UserRepositorySessionCacheTests.swift
//  DataTests
//
//  Created by 박민서 on 3/30/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest

@testable import Data
@testable import Domain

final class UserRepositorySessionCacheTests: XCTestCase {
    func test_clearSessionCaches_attemptsAllSessionScopedCacheClears() async throws {
        let networkService: SessionLifecycleUserNetworkService = .init()
        let cacheEvents: SessionCacheEventRecorder = .init()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            sessionCacheClient: makeSessionCacheClient(recorder: cacheEvents)
        )

        try await sut.clearSessionCaches()

        XCTAssertEqual(networkService.requestedPaths, [])
        await assertAllCacheClears(in: cacheEvents)
    }

    func test_clearSessionCaches_propagatesCacheClearFailure() async {
        let networkService: SessionLifecycleUserNetworkService = .init()
        let sessionCacheClient: SessionDomainCacheClient = .init(
            clearUser: { _ in throw SessionCacheTestError.clearFailed },
            clearTrainer: { _ in },
            clearTrainee: { _ in }
        )
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            sessionCacheClient: sessionCacheClient
        )

        do {
            try await sut.clearSessionCaches()
            XCTFail("Expected session cache clear failure")
        } catch {
            XCTAssertTrue(error is SessionCacheTestError)
        }

        XCTAssertEqual(networkService.requestedPaths, [])
    }

    func test_clearSessionCaches_propagatesSessionReadFailureWithoutClearingCaches() async {
        let networkService: SessionLifecycleUserNetworkService = .init()
        let cacheEvents: SessionCacheEventRecorder = .init()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            sessionTokenClient: .init(
                readSessionId: { throw SessionCacheTestError.sessionReadFailed }
            ),
            sessionCacheClient: makeSessionCacheClient(recorder: cacheEvents)
        )

        do {
            try await sut.clearSessionCaches()
            XCTFail("Expected session read failure")
        } catch {
            XCTAssertEqual(error as? SessionCacheTestError, .sessionReadFailed)
        }

        XCTAssertEqual(networkService.requestedPaths, [])
        let events: [String] = await cacheEvents.events()
        XCTAssertEqual(events, [])
    }

    func test_postLogout_doesNotClearSessionCaches() async throws {
        let networkService: SessionLifecycleUserNetworkService = .init()
        let cacheEvents: SessionCacheEventRecorder = .init()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            sessionCacheClient: makeSessionCacheClient(recorder: cacheEvents)
        )

        try await sut.postLogout()

        XCTAssertEqual(networkService.requestedPaths, ["/logout"])
        let events: [String] = await cacheEvents.events()
        XCTAssertEqual(events, [])
    }

    func test_postWithdrawal_doesNotClearSessionCaches() async throws {
        let networkService: SessionLifecycleUserNetworkService = .init()
        let cacheEvents: SessionCacheEventRecorder = .init()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            sessionCacheClient: makeSessionCacheClient(recorder: cacheEvents)
        )

        try await sut.postWithdrawal()

        XCTAssertEqual(networkService.requestedPaths, ["/members/withdraw"])
        let events: [String] = await cacheEvents.events()
        XCTAssertEqual(events, [])
    }

    func test_postLogout_doesNotClearSessionCachesWhenRemoteMutationFails() async {
        let networkService: SessionLifecycleUserNetworkService = .init(error: NetworkError.timeout)
        let cacheEvents: SessionCacheEventRecorder = .init()
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            sessionCacheClient: makeSessionCacheClient(recorder: cacheEvents)
        )

        do {
            try await sut.postLogout()
            XCTFail("Expected logout failure")
        } catch let error as NetworkError {
            guard case .timeout = error else {
                return XCTFail("Expected timeout error, got \(error)")
            }
        } catch {
            XCTFail("Expected NetworkError.timeout, got \(error)")
        }

        XCTAssertEqual(networkService.requestedPaths, ["/logout"])
        let events: [String] = await cacheEvents.events()
        XCTAssertEqual(events, [])
    }
}

private extension UserRepositorySessionCacheTests {
    func makeSUT(
        networkService: SessionLifecycleUserNetworkService,
        sessionTokenClient: SessionTokenClient = .init(readSessionId: { "session-A" }),
        sessionCacheClient: SessionDomainCacheClient
    ) -> UserRepositoryImpl {
        UserRepositoryImpl(
            networkService: networkService,
            cacheStore: SessionCacheNoopUserStore(),
            sessionTokenClient: sessionTokenClient,
            sessionCacheClient: sessionCacheClient
        )
    }

    func makeSessionCacheClient(recorder: SessionCacheEventRecorder) -> SessionDomainCacheClient {
        .init(
            clearUser: { namespace in await recorder.record("user:\(namespace)") },
            clearTrainer: { namespace in await recorder.record("trainer:\(namespace)") },
            clearTrainee: { namespace in await recorder.record("trainee:\(namespace)") }
        )
    }

    func assertAllCacheClears(in recorder: SessionCacheEventRecorder) async {
        let events: [String] = await recorder.events()
        XCTAssertEqual(events, [
            "user:session-A",
            "trainer:session-A",
            "trainee:session-A"
        ])
    }
}

private actor SessionCacheNoopUserStore: UserDomainCacheStoring {
    func loadMyPageInfo(namespace: String, maxAge: TimeInterval?) async throws -> UserMyPageEntity? { nil }
    func saveMyPageInfo(_ entity: UserMyPageEntity, namespace: String) async throws {}
    func clear(namespace: String) async throws {}
}

private actor SessionCacheEventRecorder {
    private var recordedEvents: [String] = []

    func record(_ event: String) {
        recordedEvents.append(event)
    }

    func events() -> [String] {
        recordedEvents
    }
}

private final class SessionLifecycleUserNetworkService: NetworkServing {
    private let error: Error?
    private(set) var requestedPaths: [String] = []

    init(error: Error? = nil) {
        self.error = error
    }

    func request<T: Decodable>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T {
        requestedPaths.append(target.path)
        if let error { throw error }
        guard let response: T = EmptyResponse() as? T else {
            fatalError("Unhandled decoding type: \(decodingType)")
        }
        return response
    }
}

private enum SessionCacheTestError: Error, Equatable {
    case clearFailed
    case sessionReadFailed
}
