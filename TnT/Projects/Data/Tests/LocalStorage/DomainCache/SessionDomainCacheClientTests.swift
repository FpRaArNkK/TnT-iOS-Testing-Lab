//
//  SessionDomainCacheClientTests.swift
//  DataTests
//
//  Created by 박민서 on 3/28/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Data

final class SessionDomainCacheClientTests: XCTestCase {
    func test_clear_attemptsEveryDomainCacheWhenOneClearFails() async {
        let events: SessionCacheClientEventRecorder = SessionCacheClientEventRecorder()
        let sut: SessionDomainCacheClient = .init(
            clearUser: { namespace in
                await events.record("user:\(namespace)")
                throw SessionCacheClientTestError.clearFailed
            },
            clearTrainer: { namespace in await events.record("trainer:\(namespace)") },
            clearTrainee: { namespace in await events.record("trainee:\(namespace)") }
        )

        do {
            try await sut.clear(namespace: "session-A")
            XCTFail("Expected the first cache clear error")
        } catch {
            XCTAssertEqual(error as? SessionCacheClientTestError, .clearFailed)
        }
        let recordedEvents: [String] = await events.events()

        XCTAssertEqual(recordedEvents, [
            "user:session-A",
            "trainer:session-A",
            "trainee:session-A"
        ])
    }

    func test_performMaintenance_attemptsEveryDomainCacheWhenOneCleanupFails() async {
        let events: SessionCacheClientEventRecorder = SessionCacheClientEventRecorder()
        let sut: SessionDomainCacheClient = .init(
            clearUser: { _ in },
            clearTrainer: { _ in },
            clearTrainee: { _ in },
            maintainUser: {
                await events.record("user")
                throw SessionCacheClientTestError.cleanupFailed
            },
            maintainTrainer: { await events.record("trainer") },
            maintainTrainee: { await events.record("trainee") }
        )

        do {
            try await sut.performMaintenance()
            XCTFail("Expected the first cache maintenance error")
        } catch {
            XCTAssertEqual(error as? SessionCacheClientTestError, .cleanupFailed)
        }
        let recordedEvents: [String] = await events.events()

        XCTAssertEqual(recordedEvents, ["user", "trainer", "trainee"])
    }

    func test_clear_invalidatesPermitCapturedBeforeSessionCacheClear() async throws {
        let sut: SessionDomainCacheClient = .noop
        let oldPermitValue: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        let oldPermit: SessionCacheWritePermit = try XCTUnwrap(oldPermitValue)

        try await sut.clear(namespace: "session-A")
        let newPermitValue: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        let newPermit: SessionCacheWritePermit = try XCTUnwrap(newPermitValue)
        let isOldPermitValid: Bool = await sut.isWritePermitted(oldPermit)
        let isNewPermitValid: Bool = await sut.isWritePermitted(newPermit)

        XCTAssertFalse(isOldPermitValid)
        XCTAssertTrue(isNewPermitValid)
    }

    func test_clear_quarantinesNamespaceWhenCacheClearFails() async throws {
        let sut: SessionDomainCacheClient = .init(
            clearUser: { _ in throw SessionCacheClientTestError.clearFailed },
            clearTrainer: { _ in },
            clearTrainee: { _ in }
        )
        let permitValue: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        let permit: SessionCacheWritePermit = try XCTUnwrap(permitValue)

        do {
            try await sut.clear(namespace: "session-A")
            XCTFail("Expected cache clear failure")
        } catch {
            XCTAssertEqual(error as? SessionCacheClientTestError, .clearFailed)
        }

        let isPermitValid: Bool = await sut.isWritePermitted(permit)
        let newPermit: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        XCTAssertFalse(isPermitValid)
        XCTAssertNil(newPermit)
    }

    func test_successfulClearRetry_releasesQuarantinedNamespace() async throws {
        let clearStub: SessionCacheClearStub = .init()
        let sut: SessionDomainCacheClient = .init(
            clearUser: { namespace in try await clearStub.clear(namespace: namespace) },
            clearTrainer: { _ in },
            clearTrainee: { _ in }
        )

        do {
            try await sut.clear(namespace: "session-A")
            XCTFail("Expected initial cache clear failure")
        } catch {
            XCTAssertEqual(error as? SessionCacheClientTestError, .clearFailed)
        }
        let quarantinedPermit: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        XCTAssertNil(quarantinedPermit)

        await clearStub.allowClear()
        try await sut.clear(namespace: "session-A")

        let recoveredPermit: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        XCTAssertNotNil(recoveredPermit)
    }

    func test_unrelatedScopedClearSuccess_doesNotReleasePreviousFailureQuarantine() async {
        let sut: SessionDomainCacheClient = .noop

        do {
            try await sut.clear(
                namespace: "session-A",
                scope: .user,
                operation: { throw SessionCacheClientTestError.clearFailed }
            )
            XCTFail("Expected user cache clear failure")
        } catch {
            XCTAssertEqual(error as? SessionCacheClientTestError, .clearFailed)
        }

        do {
            try await sut.clear(namespace: "session-A", scope: .trainer, operation: {})
        } catch {
            XCTFail("Expected unrelated trainer cache clear success, got \(error)")
        }

        let permit: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        XCTAssertNil(permit)
    }

    func test_matchingScopedClearRetry_releasesItsFailureQuarantine() async {
        let clearStub: SessionCacheClearStub = .init()
        let sut: SessionDomainCacheClient = .noop

        do {
            try await sut.clear(namespace: "session-A", scope: .user) {
                try await clearStub.clear(namespace: "session-A")
            }
            XCTFail("Expected initial user cache clear failure")
        } catch {
            XCTAssertEqual(error as? SessionCacheClientTestError, .clearFailed)
        }

        await clearStub.allowClear()
        do {
            try await sut.clear(namespace: "session-A", scope: .user) {
                try await clearStub.clear(namespace: "session-A")
            }
        } catch {
            XCTFail("Expected matching user cache retry success, got \(error)")
        }

        let permit: SessionCacheWritePermit? = await sut.makeWritePermit(namespace: "session-A")
        XCTAssertNotNil(permit)
    }

    func test_loadIfAccessible_discardsValueWhenClearStartsDuringRead() async throws {
        let readGate: SessionCacheReadGate = .init()
        let sut: SessionDomainCacheClient = .noop

        async let loaded: String? = sut.loadIfAccessible(namespace: "session-A") {
            await readGate.readDidStartAndWaitForRelease()
            return "stale"
        }
        await readGate.waitUntilReadStarts()
        try await sut.clear(namespace: "session-A")
        await readGate.release()

        let result: String? = try await loaded
        XCTAssertNil(result)
    }

    func test_noopClients_doNotShareWritePermitGeneration() async throws {
        let firstClient: SessionDomainCacheClient = .noop
        let secondClient: SessionDomainCacheClient = .noop
        let secondPermitValue: SessionCacheWritePermit? = await secondClient.makeWritePermit(namespace: "session-A")
        let secondPermit: SessionCacheWritePermit = try XCTUnwrap(secondPermitValue)

        try await firstClient.clear(namespace: "session-A")

        let isSecondPermitValid: Bool = await secondClient.isWritePermitted(secondPermit)
        XCTAssertTrue(isSecondPermitValid)
    }

    func test_concurrentClears_runSeriallyWithinSameNamespace() async throws {
        let clearGate: SessionCacheConcurrentClearGate = .init()
        let secondRequest: SessionCacheRequestProbe = .init()
        let sut: SessionDomainCacheClient = .init(
            clearUser: { namespace in
                try await clearGate.clear(namespace: namespace)
            },
            clearTrainer: { _ in },
            clearTrainee: { _ in }
        )

        async let firstClear: Void = sut.clear(namespace: "session-A")
        await clearGate.waitUntilFirstClearStarts()

        async let secondClear: Void = {
            await secondRequest.markRequested()
            try await sut.clear(namespace: "session-A")
        }()
        await secondRequest.waitUntilRequested()
        for _ in 0..<20 {
            await Task.yield()
        }

        await clearGate.releaseFirstClear()
        try await firstClear
        try await secondClear

        let events: [String] = await clearGate.events()
        XCTAssertEqual(events, [
            "start:session-A:1",
            "finish:session-A:1",
            "start:session-A:2",
            "finish:session-A:2"
        ])
    }
}

private actor SessionCacheClearStub {
    private var shouldFail: Bool = true

    func clear(namespace: String) throws {
        if shouldFail {
            throw SessionCacheClientTestError.clearFailed
        }
    }

    func allowClear() {
        shouldFail = false
    }
}

private actor SessionCacheReadGate {
    private var didStart: Bool = false
    private var isReleased: Bool = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func readDidStartAndWaitForRelease() async {
        didStart = true
        startWaiters.forEach { $0.resume() }
        startWaiters.removeAll()
        guard !isReleased else { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }

    func waitUntilReadStarts() async {
        guard !didStart else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func release() {
        isReleased = true
        releaseWaiters.forEach { $0.resume() }
        releaseWaiters.removeAll()
    }
}

private actor SessionCacheClientEventRecorder {
    private var recordedEvents: [String] = []

    func record(_ event: String) {
        recordedEvents.append(event)
    }

    func events() -> [String] {
        recordedEvents
    }
}

private actor SessionCacheConcurrentClearGate {
    private var clearCount: Int = 0
    private var recordedEvents: [String] = []
    private var firstClearStarted: Bool = false
    private var firstClearReleased: Bool = false
    private var firstClearStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var firstClearReleaseWaiters: [CheckedContinuation<Void, Never>] = []

    func clear(namespace: String) async throws {
        clearCount += 1
        let currentClear: Int = clearCount
        recordedEvents.append("start:\(namespace):\(currentClear)")

        if currentClear == 1 {
            firstClearStarted = true
            firstClearStartWaiters.forEach { $0.resume() }
            firstClearStartWaiters.removeAll()

            if !firstClearReleased {
                await withCheckedContinuation { firstClearReleaseWaiters.append($0) }
            }
        }

        recordedEvents.append("finish:\(namespace):\(currentClear)")
    }

    func waitUntilFirstClearStarts() async {
        guard !firstClearStarted else { return }
        await withCheckedContinuation { firstClearStartWaiters.append($0) }
    }

    func releaseFirstClear() {
        firstClearReleased = true
        firstClearReleaseWaiters.forEach { $0.resume() }
        firstClearReleaseWaiters.removeAll()
    }

    func events() -> [String] {
        recordedEvents
    }
}

private actor SessionCacheRequestProbe {
    private var requested: Bool = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func markRequested() {
        requested = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }

    func waitUntilRequested() async {
        guard !requested else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

private enum SessionCacheClientTestError: Error, Equatable {
    case clearFailed
    case cleanupFailed
}
