//
//  TrainerSessionDraftValidatorTests.swift
//  DomainTests
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Domain

final class TrainerSessionDraftValidatorTests: XCTestCase {
    func test_validate_enablesSubmit_whenRequiredFieldsArePresentAndTimeOrderIsValid() {
        let startTime: Date = Date(timeIntervalSince1970: 1_000)
        let endTime: Date = Date(timeIntervalSince1970: 4_000)

        let result: TrainerSessionDraftValidationResult = TrainerSessionDraftValidator.validate(
            hasTrainee: true,
            hasDate: true,
            startTime: startTime,
            endTime: endTime,
            memo: ""
        )

        XCTAssertEqual(result.memoState, .empty)
        XCTAssertEqual(result.timeState, .valid)
        XCTAssertTrue(result.isSubmitEnabled)
    }

    func test_validate_disablesSubmit_whenEndTimeIsNotLaterThanStartTime() {
        let startTime: Date = Date(timeIntervalSince1970: 4_000)
        let endTime: Date = Date(timeIntervalSince1970: 1_000)

        let result: TrainerSessionDraftValidationResult = TrainerSessionDraftValidator.validate(
            hasTrainee: true,
            hasDate: true,
            startTime: startTime,
            endTime: endTime,
            memo: ""
        )

        XCTAssertEqual(result.timeState, .invalid)
        XCTAssertFalse(result.isSubmitEnabled)
    }

    func test_validate_marksMemoInvalid_whenMemoExceedsThirtyCharacters() {
        let startTime: Date = Date(timeIntervalSince1970: 1_000)
        let endTime: Date = Date(timeIntervalSince1970: 4_000)

        let result: TrainerSessionDraftValidationResult = TrainerSessionDraftValidator.validate(
            hasTrainee: true,
            hasDate: true,
            startTime: startTime,
            endTime: endTime,
            memo: String(repeating: "a", count: 31)
        )

        XCTAssertEqual(result.memoState, .invalid)
        XCTAssertFalse(result.isSubmitEnabled)
    }

    func test_makeRequest_combinesDateAndTimeIntoIso8601Payload() {
        let calendar: Calendar = makeUTCCalendar()
        let date: Date = calendar.date(from: DateComponents(year: 2025, month: 1, day: 17))!
        let startTime: Date = calendar.date(from: DateComponents(hour: 10, minute: 0))!
        let endTime: Date = calendar.date(from: DateComponents(hour: 11, minute: 0))!

        let result: PostLessonEntity? = TrainerSessionDraftValidator.makeRequest(
            date: date,
            startTime: startTime,
            endTime: endTime,
            traineeId: 7,
            calendar: calendar
        )

        XCTAssertEqual(result?.traineeId, 7)
        XCTAssertEqual(result?.start, "2025-01-17T10:00:00Z")
        XCTAssertEqual(result?.end, "2025-01-17T11:00:00Z")
    }

    func test_makeRequest_returnsNil_whenRequiredInputIsMissing() {
        let result: PostLessonEntity? = TrainerSessionDraftValidator.makeRequest(
            date: nil,
            startTime: nil,
            endTime: nil,
            traineeId: nil
        )

        XCTAssertNil(result)
    }

    func test_makeRequest_formatsPayloadTimestampsAsUTC() {
        let utcCalendar: Calendar = makeUTCCalendar()
        let date: Date = utcCalendar.date(from: DateComponents(year: 2025, month: 1, day: 17))!
        let startTime: Date = utcCalendar.date(from: DateComponents(hour: 10))!
        let endTime: Date = utcCalendar.date(from: DateComponents(hour: 11))!

        let result: PostLessonEntity? = TrainerSessionDraftValidator.makeRequest(
            date: date,
            startTime: startTime,
            endTime: endTime,
            traineeId: 7,
            calendar: utcCalendar
        )

        XCTAssertEqual(result?.start, "2025-01-17T10:00:00Z")
        XCTAssertEqual(result?.end, "2025-01-17T11:00:00Z")
    }

    func test_makeRequest_returnsNil_whenEndTimeIsNotLaterThanStartTime() {
        let calendar: Calendar = .current
        let date: Date = calendar.date(from: DateComponents(year: 2025, month: 1, day: 17))!
        let startTime: Date = calendar.date(from: DateComponents(hour: 11))!
        let endTime: Date = calendar.date(from: DateComponents(hour: 10))!

        let result: PostLessonEntity? = TrainerSessionDraftValidator.makeRequest(
            date: date,
            startTime: startTime,
            endTime: endTime,
            traineeId: 7
        )

        XCTAssertNil(result)
    }

    private func makeUTCCalendar() -> Calendar {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
}
