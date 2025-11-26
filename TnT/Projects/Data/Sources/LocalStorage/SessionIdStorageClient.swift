//
//  SessionIdStorageClient.swift
//  Data
//
//  Created by 박민서 on 11/26/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct SessionIdStorageClient {
    public let read: () throws -> String?
    public let save: (String?) -> Void
    public let delete: () throws -> Void

    public init(
        read: @escaping () throws -> String?,
        save: @escaping (String?) -> Void,
        delete: @escaping () throws -> Void
    ) {
        self.read = read
        self.save = save
        self.delete = delete
    }

    public static let live: SessionIdStorageClient = .init(
        read: {
            try keyChainManager.read(for: .sessionId)
        },
        save: { sessionId in
            guard let sessionId else { return }
            try? keyChainManager.save(sessionId, for: .sessionId)
        },
        delete: {
            try keyChainManager.delete(.sessionId)
        }
    )
}
