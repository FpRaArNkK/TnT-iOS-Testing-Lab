//
//  PushTokenStorageClient.swift
//  DIContainer
//
//  Created by 박민서 on 11/26/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Dependencies

import Data

private enum PushTokenStorageClientKey: DependencyKey {
    static let liveValue: PushTokenStorageClient = .live
}

public extension DependencyValues {
    var pushTokenStorageClient: PushTokenStorageClient {
        get { self[PushTokenStorageClientKey.self] }
        set { self[PushTokenStorageClientKey.self] = newValue }
    }
}
