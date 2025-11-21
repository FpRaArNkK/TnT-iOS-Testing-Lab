//
//  TrainerSessionDraftValidator.swift
//  Domain
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct TrainerSessionDraftValidationResult: Equatable, Sendable {
    public let memoState: InputFieldState
    public let timeState: InputFieldState
    public let isSubmitEnabled: Bool

    public init(
        memoState: InputFieldState,
        timeState: InputFieldState,
        isSubmitEnabled: Bool
    ) {
        self.memoState = memoState
        self.timeState = timeState
        self.isSubmitEnabled = isSubmitEnabled
    }
}

public enum TrainerSessionDraftValidator {
    public static func validate(
        hasTrainee: Bool,
        hasDate: Bool,
        startTime: Date?,
        endTime: Date?,
        memo: String
    ) -> TrainerSessionDraftValidationResult {
        let memoState: InputFieldState = {
            guard !memo.isEmpty else { return .empty }
            return memo.count > 30 ? .invalid : .valid
        }()

        let timeState: InputFieldState = {
            guard let startTime, let endTime else { return .empty }
            return startTime < endTime ? .valid : .invalid
        }()

        let isSubmitEnabled: Bool =
            hasTrainee &&
            hasDate &&
            timeState == .valid &&
            (memoState == .empty || memoState == .valid)

        return TrainerSessionDraftValidationResult(
            memoState: memoState,
            timeState: timeState,
            isSubmitEnabled: isSubmitEnabled
        )
    }

    public static func makeRequest(
        date: Date?,
        startTime: Date?,
        endTime: Date?,
        traineeId: Int?
    ) -> PostLessonReqDTO? {
        guard let date,
              let startTime,
              let endTime,
              let traineeId,
              let start = combinedDateTime(date: date, time: startTime)?.toString(format: .ISO8601),
              let end = combinedDateTime(date: date, time: endTime)?.toString(format: .ISO8601) else {
            return nil
        }

        return PostLessonReqDTO(
            start: start,
            end: end,
            traineeId: traineeId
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
