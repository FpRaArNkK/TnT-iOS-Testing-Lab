//
//  TraineeAddDietRecordFeatureTests.swift
//  PresentationTests
//
//  Created by 박민서 on 12/1/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import DesignSystem
import Domain
import XCTest
@testable import Presentation

@MainActor
final class TraineeAddDietRecordFeatureTests: XCTestCase {
    func test_registerDietRecord_keepsStateAndSkipsSuccessPopup_whenPostDietRecordThrows() async {
        let recordDate: Date = Date(timeIntervalSince1970: 1_737_072_000)
        let store: TestStoreOf<TraineeAddDietRecordFeature> = TestStore(
            initialState: TraineeAddDietRecordFeature.State(
                dietDate: recordDate,
                dietTime: recordDate,
                dietType: .breakfast,
                dietInfo: "식단 메모",
                view_dietDateStatus: .filled,
                view_dietTimeStatus: .filled,
                view_dietInfoStatus: .filled,
                view_isSubmitButtonEnabled: true
            )
        ) {
            TraineeAddDietRecordFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeUseCase(
                postTraineeDietRecordHandler: { _, _ in
                    throw NSError(domain: "TraineeAddDietRecordFeatureTests", code: 1)
                }
            )
        }

        await store.send(.api(.registerDietRecord))
        await store.finish()
    }
}
