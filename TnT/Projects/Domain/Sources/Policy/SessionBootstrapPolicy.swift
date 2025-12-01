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

public enum SessionCheckOutcome: Equatable, Sendable {
    case success(SessionCheckEntity)
    case invalidSession
    case transportFailure
}

public struct SessionBootstrapDecision: Equatable, Sendable {
    public let userType: UserType?
    public let isConnected: Bool
    public let shouldDeleteStoredSession: Bool
    public let shouldPresentSessionExpiredPopup: Bool

    public init(
        userType: UserType?,
        isConnected: Bool,
        shouldDeleteStoredSession: Bool,
        shouldPresentSessionExpiredPopup: Bool = false
    ) {
        self.userType = userType
        self.isConnected = isConnected
        self.shouldDeleteStoredSession = shouldDeleteStoredSession
        self.shouldPresentSessionExpiredPopup = shouldPresentSessionExpiredPopup
    }
}

public enum SessionBootstrapPolicy {
    public static func plan(hasStoredSession: Bool) -> SessionBootstrapPlan {
        guard hasStoredSession else {
            return .complete(
                SessionBootstrapDecision(
                    userType: nil,
                    isConnected: false,
                    shouldDeleteStoredSession: false,
                    shouldPresentSessionExpiredPopup: false
                )
            )
        }

        return .requiresSessionCheck
    }

    public static func resolve(sessionCheck: SessionCheckEntity?) -> SessionBootstrapDecision {
        guard let sessionCheck else {
            return .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true,
                shouldPresentSessionExpiredPopup: false
            )
        }

        switch sessionCheck.memberType {
        case .trainer:
            return .init(
                userType: .trainer,
                isConnected: sessionCheck.isConnected,
                shouldDeleteStoredSession: false,
                shouldPresentSessionExpiredPopup: false
            )
        case .trainee:
            return .init(
                userType: .trainee,
                isConnected: sessionCheck.isConnected,
                shouldDeleteStoredSession: false,
                shouldPresentSessionExpiredPopup: false
            )
        case .unregistered, .unknown:
            return .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true,
                shouldPresentSessionExpiredPopup: false
            )
        }
    }

    public static func resolve(outcome: SessionCheckOutcome) -> SessionBootstrapDecision {
        switch outcome {
        case .success(let sessionCheck):
            return resolve(sessionCheck: sessionCheck)
        case .invalidSession:
            return .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true,
                shouldPresentSessionExpiredPopup: true
            )
        case .transportFailure:
            return .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: false,
                shouldPresentSessionExpiredPopup: false
            )
        }
    }
}
