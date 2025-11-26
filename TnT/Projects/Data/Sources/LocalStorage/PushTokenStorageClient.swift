//
//  PushTokenStorageClient.swift
//  Data
//
//  Created by 박민서 on 11/26/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct PushTokenStorageClient {
    public let read: () throws -> String?
    public let save: (String?) -> Void

    public init(
        read: @escaping () throws -> String?,
        save: @escaping (String?) -> Void
    ) {
        self.read = read
        self.save = save
    }

    public static let live: PushTokenStorageClient = .init(
        read: {
            try keyChainManager.read(for: .apns)
        },
        save: { token in
            guard let token else { return }
            try? keyChainManager.save(token, for: .apns)
        }
    )
}
