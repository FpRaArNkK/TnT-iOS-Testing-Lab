//
//  InputValidationResult.swift
//  Domain
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public enum InputFieldState: Equatable, Sendable {
    case empty
    case valid
    case invalid
}

public struct BasicInfoValidationResult: Equatable, Sendable {
    public let birthDateState: InputFieldState
    public let heightState: InputFieldState
    public let weightState: InputFieldState
    public let isNextButtonEnabled: Bool

    public init(
        birthDateState: InputFieldState,
        heightState: InputFieldState,
        weightState: InputFieldState,
        isNextButtonEnabled: Bool
    ) {
        self.birthDateState = birthDateState
        self.heightState = heightState
        self.weightState = weightState
        self.isNextButtonEnabled = isNextButtonEnabled
    }
}

public struct TrainingInfoValidationResult: Equatable, Sendable {
    public let startDateState: InputFieldState
    public let currentCountState: InputFieldState
    public let totalCountState: InputFieldState
    public let isNextButtonEnabled: Bool

    public init(
        startDateState: InputFieldState,
        currentCountState: InputFieldState,
        totalCountState: InputFieldState,
        isNextButtonEnabled: Bool
    ) {
        self.startDateState = startDateState
        self.currentCountState = currentCountState
        self.totalCountState = totalCountState
        self.isNextButtonEnabled = isNextButtonEnabled
    }
}

public struct InvitationCodeValidationResult: Equatable, Sendable {
    public let invitationCodeState: InputFieldState
    public let isVerifyButtonEnabled: Bool
    public let isNextButtonEnabled: Bool

    public init(
        invitationCodeState: InputFieldState,
        isVerifyButtonEnabled: Bool,
        isNextButtonEnabled: Bool
    ) {
        self.invitationCodeState = invitationCodeState
        self.isVerifyButtonEnabled = isVerifyButtonEnabled
        self.isNextButtonEnabled = isNextButtonEnabled
    }
}

public struct InvitationCodeVerificationResult: Equatable, Sendable {
    public let invitationCodeState: InputFieldState
    public let trainerName: String?
    public let isNextButtonEnabled: Bool

    public init(
        invitationCodeState: InputFieldState,
        trainerName: String?,
        isNextButtonEnabled: Bool
    ) {
        self.invitationCodeState = invitationCodeState
        self.trainerName = trainerName
        self.isNextButtonEnabled = isNextButtonEnabled
    }
}

public struct TextInputValidationResult: Equatable, Sendable {
    public let fieldState: InputFieldState
    public let isActionEnabled: Bool

    public init(
        fieldState: InputFieldState,
        isActionEnabled: Bool
    ) {
        self.fieldState = fieldState
        self.isActionEnabled = isActionEnabled
    }
}
