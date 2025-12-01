//
//  SessionBootstrapPolicyTests.swift
//  DomainTests
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Domain

final class SessionBootstrapPolicyTests: XCTestCase {
    func test_plan_requiresSessionCheck_whenStoredSessionExists() {
        let plan: SessionBootstrapPlan = SessionBootstrapPolicy.plan(hasStoredSession: true)

        XCTAssertEqual(plan, .requiresSessionCheck)
    }

    func test_plan_routesToOnboardingWithoutDeletingSession_whenStoredSessionIsMissing() {
        let plan: SessionBootstrapPlan = SessionBootstrapPolicy.plan(hasStoredSession: false)

        XCTAssertEqual(
            plan,
            .complete(
                SessionBootstrapDecision(
                    userType: nil,
                    isConnected: false,
                    shouldDeleteStoredSession: false,
                    shouldPresentSessionExpiredPopup: false
                )
            )
        )
    }

    func test_resolve_preservesTrainerRouteAndConnectionState_whenSessionCheckSucceeds() {
        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(
            sessionCheck: .init(
                isConnected: true,
                memberType: .trainer
            )
        )

        XCTAssertEqual(
            decision,
            .init(
                userType: .trainer,
                isConnected: true,
                shouldDeleteStoredSession: false,
                shouldPresentSessionExpiredPopup: false
            )
        )
    }

    func test_resolve_preservesTraineeRouteAndDisconnectedState_whenSessionCheckSucceeds() {
        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(
            sessionCheck: .init(
                isConnected: false,
                memberType: .trainee
            )
        )

        XCTAssertEqual(
            decision,
            .init(
                userType: .trainee,
                isConnected: false,
                shouldDeleteStoredSession: false,
                shouldPresentSessionExpiredPopup: false
            )
        )
    }

    func test_resolve_clearsStoredSession_whenSessionCheckFails() {
        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(sessionCheck: nil)

        XCTAssertEqual(
            decision,
            .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true,
                shouldPresentSessionExpiredPopup: false
            )
        )
    }

    func test_resolve_clearsStoredSession_whenMemberTypeIsUnregistered() {
        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(
            sessionCheck: .init(
                isConnected: true,
                memberType: .unregistered
            )
        )

        XCTAssertEqual(
            decision,
            .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true,
                shouldPresentSessionExpiredPopup: false
            )
        )
    }

    func test_resolve_clearsStoredSession_whenMemberTypeIsUnknown() {
        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(
            sessionCheck: .init(
                isConnected: true,
                memberType: .unknown
            )
        )

        XCTAssertEqual(
            decision,
            .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true,
                shouldPresentSessionExpiredPopup: false
            )
        )
    }

    func test_resolve_outcome_marksPopupAndDeletesSession_whenOutcomeIsInvalidSession() {
        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(outcome: .invalidSession)

        XCTAssertEqual(
            decision,
            .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: true,
                shouldPresentSessionExpiredPopup: true
            )
        )
    }

    func test_resolve_outcome_preservesSession_whenOutcomeIsTransportFailure() {
        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(outcome: .transportFailure)

        XCTAssertEqual(
            decision,
            .init(
                userType: nil,
                isConnected: false,
                shouldDeleteStoredSession: false,
                shouldPresentSessionExpiredPopup: false
            )
        )
    }
}
