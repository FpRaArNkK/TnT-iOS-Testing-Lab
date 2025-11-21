//
//  SessionStorageClient.swift
//  DIContainer
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Dependencies

import Data

public struct SessionStorageClient: Sendable {
    public var readSessionId: @Sendable () throws -> String?
    public var saveSessionId: @Sendable (String?) -> Void
    public var deleteSessionId: @Sendable () throws -> Void

    public init(
        readSessionId: @escaping @Sendable () throws -> String?,
        saveSessionId: @escaping @Sendable (String?) -> Void,
        deleteSessionId: @escaping @Sendable () throws -> Void
    ) {
        self.readSessionId = readSessionId
        self.saveSessionId = saveSessionId
        self.deleteSessionId = deleteSessionId
    }
}

private enum SessionStorageClientKey: DependencyKey {
    static let liveValue: SessionStorageClient = .init(
        readSessionId: {
            try keyChainManager.read(for: .sessionId)
        },
        saveSessionId: { sessionId in
            guard let sessionId else { return }
            try? keyChainManager.save(sessionId, for: .sessionId)
        },
        deleteSessionId: {
            try keyChainManager.delete(.sessionId)
        }
    )
}

public extension DependencyValues {
    var sessionStorageClient: SessionStorageClient {
        get { self[SessionStorageClientKey.self] }
        set { self[SessionStorageClientKey.self] = newValue }
    }
}
