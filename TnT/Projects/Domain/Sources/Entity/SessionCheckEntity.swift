//
//  SessionCheckEntity.swift
//  Domain
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public enum SessionMemberType: Equatable, Sendable {
    case trainer
    case trainee
    case unregistered
    case unknown
}

public struct SessionCheckEntity: Equatable, Sendable {
    public let isConnected: Bool
    public let memberType: SessionMemberType

    public init(
        isConnected: Bool,
        memberType: SessionMemberType
    ) {
        self.isConnected = isConnected
        self.memberType = memberType
    }
}
