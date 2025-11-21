//
//  SessionBootstrapPolicy.swift
//  Domain
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public enum SessionBootstrapPlan: Equatable, Sendable {
    case requiresSessionCheck
    case complete(SessionBootstrapDecision)
}

public struct SessionBootstrapDecision: Equatable, Sendable {
    public let userType: UserType?
    public let isConnected: Bool
    public let shouldDeleteStoredSession: Bool

    public init(
        userType: UserType?,
        isConnected: Bool,
        shouldDeleteStoredSession: Bool
    ) {
        self.userType = userType
        self.isConnected = isConnected
        self.shouldDeleteStoredSession = shouldDeleteStoredSession
    }
}

public enum SessionBootstrapPolicy {
    public static func plan(hasStoredSession: Bool) -> SessionBootstrapPlan {
        guard hasStoredSession else {
            return .complete(
                SessionBootstrapDecision(
                    userType: nil,
                    isConnected: false,
                    shouldDeleteStoredSession: false
                )
            )
        }

        return .requiresSessionCheck
    }

    public static func resolve(sessionCheck: GetSessionCheckResDTO?) -> SessionBootstrapDecision {
        guard let sessionCheck else {
            return .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true
            )
        }

        switch sessionCheck.memberType {
        case .trainer:
            return .init(
                userType: .trainer,
                isConnected: sessionCheck.isConnected,
                shouldDeleteStoredSession: false
            )
        case .trainee:
            return .init(
                userType: .trainee,
                isConnected: sessionCheck.isConnected,
                shouldDeleteStoredSession: false
            )
        case .unregistered, .unknown:
            return .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true
            )
        }
    }
}
