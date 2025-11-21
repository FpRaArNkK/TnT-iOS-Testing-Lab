//
//  DietRecordDraftValidatorTests.swift
//  DomainTests
//
//  Created by 박민서 on 11/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Domain

final class DietRecordDraftValidatorTests: XCTestCase {
    func test_validate_enablesSubmit_whenDateTimeTypeAndMemoAreValid() {
        let now: Date = Date(timeIntervalSince1970: 2_000_000)
        let dietDate: Date = Date(timeIntervalSince1970: 1_000_000)
        let dietTime: Date = Date(timeIntervalSince1970: 3_600)

        let result: DietRecordDraftValidationResult = DietRecordDraftValidator.validate(
            dietDate: dietDate,
            dietTime: dietTime,
            dietType: .breakfast,
            dietInfo: "닭가슴살과 샐러드",
            now: now
        )

        XCTAssertEqual(result.infoState, .valid)
        XCTAssertTrue(result.isSubmitEnabled)
    }

    func test_validate_disablesSubmit_whenCombinedDateTimeIsInTheFuture() {
        let now: Date = Date(timeIntervalSince1970: 1_000_000)
        let dietDate: Date = Date(timeIntervalSince1970: 2_000_000)
        let dietTime: Date = Date(timeIntervalSince1970: 3_600)

        let result: DietRecordDraftValidationResult = DietRecordDraftValidator.validate(
            dietDate: dietDate,
            dietTime: dietTime,
            dietType: .lunch,
            dietInfo: "샌드위치",
            now: now
        )

        XCTAssertEqual(result.infoState, .valid)
        XCTAssertFalse(result.isSubmitEnabled)
    }

    func test_validate_marksMemoInvalid_whenMemoExceedsOneHundredCharacters() {
        let result: DietRecordDraftValidationResult = DietRecordDraftValidator.validate(
            dietDate: Date(timeIntervalSince1970: 1_000_000),
            dietTime: Date(timeIntervalSince1970: 3_600),
            dietType: .dinner,
            dietInfo: String(repeating: "a", count: 101),
            now: Date(timeIntervalSince1970: 2_000_000)
        )

        XCTAssertEqual(result.infoState, .invalid)
        XCTAssertFalse(result.isSubmitEnabled)
    }

    func test_makeRequest_combinesDateTimeAndUsesDietTypeRawValue() {
        let calendar: Calendar = .current
        let dietDate: Date = calendar.date(from: DateComponents(year: 2025, month: 1, day: 17))!
        let dietTime: Date = calendar.date(from: DateComponents(hour: 8, minute: 30))!

        let result: PostTraineeDietRecordReqDTO? = DietRecordDraftValidator.makeRequest(
            dietDate: dietDate,
            dietTime: dietTime,
            dietType: .breakfast,
            dietInfo: "오트밀"
        )

        XCTAssertEqual(result?.date, "2025-01-17T08:30:00Z")
        XCTAssertEqual(result?.dietType, "breakfast")
        XCTAssertEqual(result?.memo, "오트밀")
    }

    func test_makeRequest_returnsNil_whenRequiredInputIsMissing() {
        let result: PostTraineeDietRecordReqDTO? = DietRecordDraftValidator.makeRequest(
            dietDate: nil,
            dietTime: nil,
            dietType: nil,
            dietInfo: ""
        )

        XCTAssertNil(result)
    }
}
