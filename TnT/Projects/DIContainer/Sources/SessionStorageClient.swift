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
    public var saveSessionId: @Sendable (String) throws -> Void
    public var deleteSessionId: @Sendable () throws -> Void

    public init(
        readSessionId: @escaping @Sendable () throws -> String?,
        saveSessionId: @escaping @Sendable (String) throws -> Void,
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
            try SessionIdStorageClient.live.read()
        },
        saveSessionId: { sessionId in
            try SessionIdStorageClient.live.save(sessionId)
        },
        deleteSessionId: {
            try SessionIdStorageClient.live.delete()
        }
    )
}

public extension DependencyValues {
    var sessionStorageClient: SessionStorageClient {
        get { self[SessionStorageClientKey.self] }
        set { self[SessionStorageClientKey.self] = newValue }
    }
}
