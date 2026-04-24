//
//  TraineeHomeFeatureTests.swift
//  PresentationTests
//
//  Created by 박민서 on 4/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import Domain
import XCTest
@testable import Presentation

@MainActor
final class TraineeHomeFeatureTests: XCTestCase {
    func test_setContent_ignoresResponseForPreviouslySelectedDate() async {
        let selectedDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let currentRecord: RecordListItemEntity = makeRecord(id: 18, title: "현재 식단")
        let staleRecord: RecordListItemEntity = makeRecord(id: 17, title: "이전 식단")
        let store: TestStoreOf<TraineeHomeFeature> = TestStore(
            initialState: TraineeHomeFeature.State(
                selectedDate: selectedDate,
                records: [currentRecord]
            )
        ) {
            TraineeHomeFeature()
        }

        await store.send(
            .setContent(
                requestedDate: "2025-01-17",
                session: nil,
                records: [staleRecord]
            )
        )

        XCTAssertEqual(store.state.records, [currentRecord])
    }

    func test_selectedDateChange_keepsLatestContentWhenPreviousRequestFinishesLast() async {
        let firstDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 17)
        )!
        let secondDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let gate: TraineeHomeDetailGate = TraineeHomeDetailGate()
        let firstRecord: RecordListItemEntity = makeRecord(id: 17, title: "이전 식단")
        let secondRecord: RecordListItemEntity = makeRecord(id: 18, title: "현재 식단")
        let store: TestStoreOf<TraineeHomeFeature> = TestStore(
            initialState: TraineeHomeFeature.State(selectedDate: firstDate)
        ) {
            TraineeHomeFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeHomeUseCase { date in
                await gate.response(for: date)
            }
        }
        store.exhaustivity = .off

        await store.send(.api(.getActiveDateDetail(date: firstDate)))
        await gate.waitUntilRequested("2025-01-17")

        await store.send(.view(.binding(.set(\.selectedDate, secondDate)))) {
            $0.selectedDate = secondDate
        }
        await gate.waitUntilRequested("2025-01-18")

        await gate.resume(
            date: "2025-01-18",
            with: .init(date: "2025-01-18", sessionInfo: nil, records: [secondRecord])
        )
        await store.receive(\.setContent) {
            $0.records = [secondRecord]
        }

        await gate.resume(
            date: "2025-01-17",
            with: .init(date: "2025-01-17", sessionInfo: nil, records: [firstRecord])
        )
        await store.finish()

        XCTAssertEqual(store.state.records, [secondRecord])
    }

    func test_getActiveDateDetail_keepsExistingContentWhenUseCaseThrows() async {
        let selectedDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let existingRecord: RecordListItemEntity = makeRecord(id: 18, title: "기존 식단")
        let store: TestStoreOf<TraineeHomeFeature> = TestStore(
            initialState: TraineeHomeFeature.State(
                selectedDate: selectedDate,
                records: [existingRecord]
            )
        ) {
            TraineeHomeFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeHomeUseCase { _ in
                throw TraineeHomeFeatureTestError.loadFailed
            }
        }
        store.exhaustivity = .off

        await store.send(.api(.getActiveDateDetail(date: selectedDate)))
        await store.receive(\.contentLoadFailed)
        await store.finish()

        XCTAssertEqual(store.state.records, [existingRecord])
    }

    func test_getActiveDateDetail_ignoresCancellationWithoutFailureAction() async {
        let selectedDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let store: TestStoreOf<TraineeHomeFeature> = TestStore(
            initialState: TraineeHomeFeature.State(selectedDate: selectedDate)
        ) {
            TraineeHomeFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeHomeUseCase { _ in
                throw CancellationError()
            }
        }

        await store.send(.api(.getActiveDateDetail(date: selectedDate)))
        await store.finish()
    }

    func test_getActiveDateList_keepsExistingEventsWhenUseCaseThrows() async {
        let existingDate: Date = Date(timeIntervalSince1970: 1_737_072_000)
        let store: TestStoreOf<TraineeHomeFeature> = TestStore(
            initialState: TraineeHomeFeature.State(events: [existingDate: 2])
        ) {
            TraineeHomeFeature()
        } withDependencies: {
            $0.traineeUseCase = StubTraineeHomeUseCase(
                getActiveDateListHandler: { _, _ in
                    throw TraineeHomeFeatureTestError.loadFailed
                },
                getActiveDateDetailHandler: { _ in
                    .init(date: "", sessionInfo: nil, records: [])
                }
            )
        }

        await store.send(
            .api(
                .getActiveDateList(
                    startDate: Date(timeIntervalSince1970: 1_737_072_000),
                    endDate: Date(timeIntervalSince1970: 1_737_158_400)
                )
            )
        )
        await store.receive(\.contentLoadFailed)
        await store.finish()

        XCTAssertEqual(store.state.events, [existingDate: 2])
    }

    private func makeRecord(id: Int, title: String) -> RecordListItemEntity {
        RecordListItemEntity(
            id: id,
            type: .diet(type: .breakfast),
            date: nil,
            title: title,
            hasFeedBack: false,
            imageUrl: nil
        )
    }
}

private struct StubTraineeHomeUseCase: TraineeUseCase {
    var getActiveDateListHandler: @Sendable (String, String) async throws -> [Date] = { _, _ in [] }
    let getActiveDateDetailHandler: @Sendable (String) async throws -> TraineeActiveDateDetailEntity

    func validateInvitationCode(_ code: String) -> Bool { false }

    func validateInvitationCodeInput(_ code: String) -> InvitationCodeValidationResult {
        .init(invitationCodeState: .empty, isVerifyButtonEnabled: false, isNextButtonEnabled: false)
    }

    func validateStartDate(_ startDate: String) -> Bool { false }
    func validatePtCount(_ count: String) -> Bool { false }

    func validateTrainingInfo(
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> TrainingInfoValidationResult {
        .init(
            startDateState: .empty,
            currentCountState: .empty,
            totalCountState: .empty,
            isNextButtonEnabled: false
        )
    }

    func makeConnectTrainerRequest(
        invitationCode: String,
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> PostConnectTrainerEntity? { nil }

    func verifyTrainerInvitationCode(_ code: String) async throws -> InvitationCodeVerificationResult {
        .init(invitationCodeState: .empty, trainerName: nil, isNextButtonEnabled: false)
    }

    func connectTrainer(_ entity: PostConnectTrainerEntity) async throws -> ConnectionInfoEntity {
        .init(trainerName: "", traineeName: "", trainerProfileImageUrl: "", traineeProfileImageUrl: "")
    }

    func postTraineeDietRecord(_ entity: PostTraineeDietRecordEntity, imgData: Data?) async throws {}
    func getActiveDateList(startDate: String, endDate: String) async throws -> [Date] {
        try await getActiveDateListHandler(startDate, endDate)
    }

    func getActiveDateDetail(date: String) async throws -> TraineeActiveDateDetailEntity {
        try await getActiveDateDetailHandler(date)
    }

    func getDietRecordDetail(dietId: Int) async throws -> RecordListItemEntity {
        fatalError("Unused")
    }
}

private actor TraineeHomeDetailGate {
    private var requestedDates: Set<String> = []
    private var requestWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var responseWaiters: [String: CheckedContinuation<TraineeActiveDateDetailEntity, Never>] = [:]

    func response(for date: String) async -> TraineeActiveDateDetailEntity {
        requestedDates.insert(date)
        requestWaiters.removeValue(forKey: date)?.forEach { $0.resume() }
        return await withCheckedContinuation { responseWaiters[date] = $0 }
    }

    func waitUntilRequested(_ date: String) async {
        guard !requestedDates.contains(date) else { return }
        await withCheckedContinuation { requestWaiters[date, default: []].append($0) }
    }

    func resume(date: String, with response: TraineeActiveDateDetailEntity) {
        responseWaiters.removeValue(forKey: date)?.resume(returning: response)
    }
}

private enum TraineeHomeFeatureTestError: Error {
    case loadFailed
}
