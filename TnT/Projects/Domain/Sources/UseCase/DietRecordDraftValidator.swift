//
//  DietRecordDraftValidator.swift
//  Domain
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct DietRecordDraftValidationResult: Equatable, Sendable {
    public let infoState: InputFieldState
    public let isSubmitEnabled: Bool

    public init(
        infoState: InputFieldState,
        isSubmitEnabled: Bool
    ) {
        self.infoState = infoState
        self.isSubmitEnabled = isSubmitEnabled
    }
}

public enum DietRecordDraftValidator {
    public static func validate(
        dietDate: Date?,
        dietTime: Date?,
        dietType: DietType?,
        dietInfo: String,
        now: Date = .now
    ) -> DietRecordDraftValidationResult {
        let infoState: InputFieldState = {
            guard !dietInfo.isEmpty else { return .empty }
            return dietInfo.count > 100 ? .invalid : .valid
        }()

        guard let dietDate,
              let dietTime,
              let combinedDate = combinedDateTime(date: dietDate, time: dietTime),
              combinedDate <= now,
              dietType != nil,
              infoState == .valid else {
            return DietRecordDraftValidationResult(
                infoState: infoState,
                isSubmitEnabled: false
            )
        }

        return DietRecordDraftValidationResult(
            infoState: infoState,
            isSubmitEnabled: true
        )
    }

    public static func makeRequest(
        dietDate: Date?,
        dietTime: Date?,
        dietType: DietType?,
        dietInfo: String
    ) -> PostTraineeDietRecordReqDTO? {
        guard let dietDate,
              let dietTime,
              let dietType,
              let combinedDate = combinedDateTime(date: dietDate, time: dietTime)?.toString(format: .ISO8601) else {
            return nil
        }

        return PostTraineeDietRecordReqDTO(
            date: combinedDate,
            dietType: dietType.rawValue,
            memo: dietInfo
        )
    }

    private static func combinedDateTime(date: Date, time: Date) -> Date? {
        let calendar = Calendar.current
        let dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: time)

        return calendar.date(from: DateComponents(
            year: dateComponents.year,
            month: dateComponents.month,
            day: dateComponents.day,
            hour: timeComponents.hour,
            minute: timeComponents.minute,
            second: timeComponents.second
        ))
    }
}
