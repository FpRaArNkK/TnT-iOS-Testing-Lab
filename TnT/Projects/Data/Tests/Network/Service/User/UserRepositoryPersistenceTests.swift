//
//  UserRepositoryPersistenceTests.swift
//  DataTests
//
//  Created by 박민서 on 3/30/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data
@testable import Domain

final class UserRepositoryPersistenceTests: XCTestCase {
    func test_getMyPageInfo_repairsCorruptPersistedSnapshotWithNetworkResult() async throws {
        let baseDirectory: URL = makeTemporaryCacheDirectory()
        try seedCorruptMyPageSnapshot(baseDirectory: baseDirectory)
        let networkService: PersistenceUserNetworkService = .init(responseName: "repaired")
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: UserDomainCacheStore(baseDirectory: baseDirectory)
        )

        let result: UserMyPageEntity = try await sut.getMyPageInfo()
        let reopenedStore: UserDomainCacheStore = UserDomainCacheStore(baseDirectory: baseDirectory)
        let persisted: UserMyPageEntity? = try await reopenedStore.loadMyPageInfo(
            namespace: "session-A",
            maxAge: nil
        )

        XCTAssertEqual(result.name, "repaired")
        XCTAssertEqual(persisted?.name, "repaired")
        XCTAssertEqual(persisted?.trainee?.cautionNote, "무릎 주의")
    }

    func test_getMyPageInfo_preservesNetworkFailureWhenPersistedSnapshotIsCorrupt() async throws {
        let baseDirectory: URL = makeTemporaryCacheDirectory()
        try seedCorruptMyPageSnapshot(baseDirectory: baseDirectory)
        let sut: UserRepositoryImpl = makeSUT(
            networkService: PersistenceUserNetworkService(error: NetworkError.timeout),
            cacheStore: UserDomainCacheStore(baseDirectory: baseDirectory)
        )

        do {
            _ = try await sut.getMyPageInfo()
            XCTFail("Expected the network failure after corrupt cache fallback fails")
        } catch let error as NetworkError {
            guard case .timeout = error else {
                return XCTFail("Expected timeout error, got \(error)")
            }
        } catch {
            XCTFail("Expected NetworkError.timeout, got \(error)")
        }
    }

    func test_getMyPageInfo_doesNotRepopulateSessionCacheWhenClearFinishesDuringRequest() async throws {
        let cacheStore: RaceUserDomainCacheStore = .init()
        let requestGate: UserAsyncGate = .init()
        let networkService: PersistenceUserNetworkService = .init(
            responseName: "late-response",
            requestGate: requestGate
        )
        let sessionCacheClient: SessionDomainCacheClient = .init(
            clearUser: { namespace in try await cacheStore.clear(namespace: namespace) },
            clearTrainer: { _ in },
            clearTrainee: { _ in }
        )
        let sut: UserRepositoryImpl = makeSUT(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionCacheClient: sessionCacheClient
        )

        async let result: UserMyPageEntity = sut.getMyPageInfo()
        await requestGate.waitUntilStarted()
        try await sessionCacheClient.clear(namespace: "session-A")
        await requestGate.release()

        let fetched: UserMyPageEntity = try await result
        let saved: UserMyPageEntity? = await cacheStore.savedValue()
        XCTAssertEqual(fetched.name, "late-response")
        XCTAssertNil(saved)
    }

    func test_getMyPageInfo_doesNotRepopulateSessionCacheWhenClearStartsAfterWriteBegins() async throws {
        let saveGate: UserAsyncGate = .init()
        let cacheStore: SaveGatedUserDomainCacheStore = .init(saveGate: saveGate)
        let sessionCacheClient: SessionDomainCacheClient = .init(
            clearUser: { namespace in try await cacheStore.clear(namespace: namespace) },
            clearTrainer: { _ in },
            clearTrainee: { _ in }
        )
        let sut: UserRepositoryImpl = makeSUT(
            networkService: PersistenceUserNetworkService(responseName: "late-save"),
            cacheStore: cacheStore,
            sessionCacheClient: sessionCacheClient
        )
        let observedPermitValue: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(
            namespace: "session-A"
        )
        let observedPermit: SessionCacheWritePermit = try XCTUnwrap(observedPermitValue)

        async let result: UserMyPageEntity = sut.getMyPageInfo()
        await saveGate.waitUntilStarted()

        async let clear: Void = sessionCacheClient.clear(namespace: "session-A")
        await waitUntilPermitIsInvalid(observedPermit, client: sessionCacheClient)
        await saveGate.release()

        let fetched: UserMyPageEntity = try await result
        try await clear
        let saved: UserMyPageEntity? = await cacheStore.savedValue()

        XCTAssertEqual(fetched.name, "late-save")
        XCTAssertNil(saved)
    }
}

private extension UserRepositoryPersistenceTests {
    func makeSUT(
        networkService: any NetworkServing,
        cacheStore: any UserDomainCacheStoring,
        sessionCacheClient: SessionDomainCacheClient = .noop
    ) -> UserRepositoryImpl {
        UserRepositoryImpl(
            networkService: networkService,
            cacheStore: cacheStore,
            sessionTokenClient: .init(readSessionId: { "session-A" }),
            sessionCacheClient: sessionCacheClient
        )
    }

    func makeTemporaryCacheDirectory() -> URL {
        let directory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("UserRepositoryPersistenceTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    func seedCorruptMyPageSnapshot(baseDirectory: URL) throws {
        let directory: URL = baseDirectory.appendingPathComponent("UserDomainCache", isDirectory: true)
        let key: DomainCacheKey = .init(namespace: "session-A", components: ["my-page-info"])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("corrupt-snapshot".utf8).write(to: directory.appendingPathComponent(key.fileName))
    }

    func waitUntilPermitIsInvalid(
        _ permit: SessionCacheWritePermit,
        client: SessionDomainCacheClient
    ) async {
        while await client.isWritePermitted(permit) {
            await Task.yield()
        }
    }
}

private actor RaceUserDomainCacheStore: UserDomainCacheStoring {
    private var value: UserMyPageEntity?

    func loadMyPageInfo(namespace: String, maxAge: TimeInterval?) async throws -> UserMyPageEntity? {
        value
    }

    func saveMyPageInfo(_ entity: UserMyPageEntity, namespace: String) async throws {
        value = entity
    }

    func clear(namespace: String) async throws {
        value = nil
    }

    func savedValue() -> UserMyPageEntity? {
        value
    }
}

private actor SaveGatedUserDomainCacheStore: UserDomainCacheStoring {
    private let saveGate: UserAsyncGate
    private var value: UserMyPageEntity?

    init(saveGate: UserAsyncGate) {
        self.saveGate = saveGate
    }

    func loadMyPageInfo(namespace: String, maxAge: TimeInterval?) async throws -> UserMyPageEntity? {
        value
    }

    func saveMyPageInfo(_ entity: UserMyPageEntity, namespace: String) async throws {
        await saveGate.startAndWaitForRelease()
        value = entity
    }

    func clear(namespace: String) async throws {
        value = nil
    }

    func savedValue() -> UserMyPageEntity? {
        value
    }
}

private actor UserAsyncGate {
    private var didStart: Bool = false
    private var isReleased: Bool = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func startAndWaitForRelease() async {
        didStart = true
        startWaiters.forEach { $0.resume() }
        startWaiters.removeAll()
        guard !isReleased else { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }

    func waitUntilStarted() async {
        guard !didStart else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func release() {
        isReleased = true
        releaseWaiters.forEach { $0.resume() }
        releaseWaiters.removeAll()
    }
}

private final class PersistenceUserNetworkService: NetworkServing {
    private let responseData: Data
    private let error: Error?
    private let requestGate: UserAsyncGate?

    init(
        responseName: String = "network",
        error: Error? = nil,
        requestGate: UserAsyncGate? = nil
    ) {
        self.responseData = makePersistenceMyPageResponseData(name: responseName)
        self.error = error
        self.requestGate = requestGate
    }

    func request<T: Decodable>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T {
        await requestGate?.startAndWaitForRelease()
        if let error { throw error }
        return try JSONDecoder(setting: .defaultSetting).decode(decodingType, from: responseData)
    }
}

private func makePersistenceMyPageResponseData(name: String) -> Data {
    Data("""
    {
      "name": "\(name)",
      "email": "\(name)@example.com",
      "profileImageUrl": "https://example.com/\(name).png",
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
}
