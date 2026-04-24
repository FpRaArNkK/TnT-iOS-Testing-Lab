//
//  TrainerHomeFeatureTests.swift
//  PresentationTests
//
//  Created by 박민서 on 12/1/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import Domain
import XCTest
@testable import Presentation

@MainActor
final class TrainerHomeFeatureTests: XCTestCase {
    func test_onAppear_startsInitialHomeRequests() async {
        let selectedDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 17)
        )!
        let monthlyRequests: LockIsolated<[String]> = LockIsolated([])
        let dateRequests: LockIsolated<[String]> = LockIsolated([])
        let sessions: GetDateSessionListEntity = .init(count: 0, date: "2025-01-17", lessons: [])
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(selectedDate: selectedDate)
        ) {
            TrainerHomeFeature()
        } withDependencies: {
            $0.trainerUseCase = StubTrainerHomeUseCase(
                getMonthlyLessonListHandler: { year, month in
                    monthlyRequests.withValue { $0.append("\(year)-\(month)") }
                    return []
                },
                getDateSessionListHandler: { date in
                    dateRequests.withValue { $0.append(date) }
                    return sessions
                }
            )
        }
        store.exhaustivity = .off

        await store.send(.view(.onAppear))
        await store.finish()

        XCTAssertEqual(monthlyRequests.value.sorted(), ["2024-12", "2025-1", "2025-2"])
        XCTAssertEqual(dateRequests.value, ["2025-01-17"])
    }

    func test_fetchMonthlyLessons_keepsExistingEvents_whenUseCaseThrows() async {
        let existingDate: Date = Date(timeIntervalSince1970: 1_737_072_000)
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(
                events: [existingDate: 2]
            )
        ) {
            TrainerHomeFeature()
        } withDependencies: {
            $0.trainerUseCase = StubTrainerHomeUseCase(
                getMonthlyLessonListHandler: { _, _ in
                    throw NSError(domain: "TrainerHomeFeatureTests", code: 1)
                }
            )
        }
        store.exhaustivity = .off

        await store.send(.view(.fetchMonthlyLessons(year: 2025, month: 1)))
        await store.receive(\.contentLoadFailed)
        await store.finish()

        XCTAssertEqual(store.state.events, [existingDate: 2])
    }

    func test_settingSessionList_recordsContentReadyMarker() async {
        let fixedDate: Date = Date(timeIntervalSince1970: 1_737_072_000)
        let metricsRecorder: ScreenPerformanceMetricsRecorderSpy = ScreenPerformanceMetricsRecorderSpy(now: fixedDate)
        let sessions: GetDateSessionListEntity = .init(count: 0, date: "2025-01-17", lessons: [])
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(selectedDate: fixedDate)
        ) {
            TrainerHomeFeature()
        } withDependencies: {
            $0.screenPerformanceMetricsRecorder = metricsRecorder.recorder
        }

        await store.send(
            .view(
                .settingSessionList(
                    requestedDate: sessions.date,
                    sessions: sessions
                )
            )
        ) { state in
            state.tappedsessionInfo = sessions
        }

        XCTAssertEqual(metricsRecorder.events(), [
            .init(
                screen: "trainer_home",
                marker: "content_ready",
                timestamp: fixedDate
            )
        ])
    }

    func test_settingSessionList_ignoresResponseForPreviouslySelectedDate() async {
        let selectedDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let currentSessions: GetDateSessionListEntity = .init(
            count: 0,
            date: "2025-01-18",
            lessons: []
        )
        let staleSessions: GetDateSessionListEntity = .init(
            count: 1,
            date: "2025-01-17",
            lessons: []
        )
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(
                selectedDate: selectedDate,
                tappedsessionInfo: currentSessions
            )
        ) {
            TrainerHomeFeature()
        }

        await store.send(
            .view(
                .settingSessionList(
                    requestedDate: "2025-01-17",
                    sessions: staleSessions
                )
            )
        )

        XCTAssertEqual(store.state.tappedsessionInfo, currentSessions)
    }

    func test_selectedDateChange_keepsLatestSessionsWhenPreviousRequestFinishesLast() async {
        let firstDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 17)
        )!
        let secondDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let gate: TrainerHomeSessionGate = TrainerHomeSessionGate()
        let firstSessions: GetDateSessionListEntity = .init(
            count: 1,
            date: "2025-01-17",
            lessons: []
        )
        let secondSessions: GetDateSessionListEntity = .init(
            count: 2,
            date: "2025-01-18",
            lessons: []
        )
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(selectedDate: firstDate)
        ) {
            TrainerHomeFeature()
        } withDependencies: {
            $0.trainerUseCase = StubTrainerHomeUseCase(
                getDateSessionListHandler: { date in await gate.response(for: date) }
            )
        }
        store.exhaustivity = .off

        await store.send(.view(.calendarDateTap))
        await gate.waitUntilRequested("2025-01-17")

        await store.send(.view(.binding(.set(\.selectedDate, secondDate)))) {
            $0.selectedDate = secondDate
        }
        await gate.waitUntilRequested("2025-01-18")

        await gate.resume(date: "2025-01-18", with: secondSessions)
        await store.receive(\.view.settingSessionList) {
            $0.tappedsessionInfo = secondSessions
        }

        await gate.resume(date: "2025-01-17", with: firstSessions)
        await store.finish()

        XCTAssertEqual(store.state.tappedsessionInfo, secondSessions)
    }

    func test_calendarDateTap_keepsExistingSessionsWhenUseCaseThrows() async {
        let selectedDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let existingSessions: GetDateSessionListEntity = .init(
            count: 2,
            date: "2025-01-18",
            lessons: []
        )
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(
                selectedDate: selectedDate,
                tappedsessionInfo: existingSessions
            )
        ) {
            TrainerHomeFeature()
        } withDependencies: {
            $0.trainerUseCase = StubTrainerHomeUseCase(
                getDateSessionListHandler: { _ in
                    throw TrainerHomeFeatureTestError.loadFailed
                }
            )
        }
        store.exhaustivity = .off

        await store.send(.view(.calendarDateTap))
        await store.receive(\.contentLoadFailed)
        await store.finish()

        XCTAssertEqual(store.state.tappedsessionInfo, existingSessions)
    }

    func test_calendarDateTap_ignoresCancellationWithoutFailureAction() async {
        let selectedDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(selectedDate: selectedDate)
        ) {
            TrainerHomeFeature()
        } withDependencies: {
            $0.trainerUseCase = StubTrainerHomeUseCase(
                getDateSessionListHandler: { _ in throw CancellationError() }
            )
        }

        await store.send(.view(.calendarDateTap))
        await store.finish()
    }

    func test_selectedDateChange_doesNotRestoreCapturedEventsWhenPreviousRequestFinishesLast() async {
        let firstDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 17)
        )!
        let secondDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 18)
        )!
        let eventDate: Date = Calendar.current.date(
            from: DateComponents(year: 2025, month: 1, day: 20)
        )!
        let gate: TrainerHomeSessionGate = TrainerHomeSessionGate()
        let store: TestStoreOf<TrainerHomeFeature> = TestStore(
            initialState: TrainerHomeFeature.State(
                selectedDate: firstDate,
                events: [eventDate: 1]
            )
        ) {
            TrainerHomeFeature()
        } withDependencies: {
            $0.trainerUseCase = StubTrainerHomeUseCase(
                getDateSessionListHandler: { date in await gate.response(for: date) }
            )
        }
        store.exhaustivity = .off

        await store.send(.view(.calendarDateTap))
        await gate.waitUntilRequested("2025-01-17")

        await store.send(.view(.updateEvents([eventDate: 7]))) {
            $0.events[eventDate] = 7
        }
        await store.send(.view(.binding(.set(\.selectedDate, secondDate)))) {
            $0.selectedDate = secondDate
        }
        await gate.waitUntilRequested("2025-01-18")

        await gate.resume(
            date: "2025-01-18",
            with: .init(count: 0, date: "2025-01-18", lessons: [])
        )
        await store.receive(\.view.settingSessionList)

        await gate.resume(
            date: "2025-01-17",
            with: .init(count: 0, date: "2025-01-17", lessons: [])
        )
        await store.finish()

        XCTAssertEqual(store.state.events[eventDate], 7)
    }

}

private struct StubTrainerHomeUseCase: TrainerUseCase {
    var getMonthlyLessonListHandler: @Sendable (Int, Int) async throws -> [DailyLessonCountEntity] = { _, _ in [] }
    var getActiveTraineesListHandler: @Sendable () async throws -> GetActiveTraineesListResEntity = {
        .init(trainees: [])
    }
    var getDateSessionListHandler: @Sendable (String) async throws -> GetDateSessionListEntity = { date in
        .init(count: 0, date: date, lessons: [])
    }
    var putCompleteLessonHandler: @Sendable (Int) async throws -> Void = { _ in }

    func getVerifyInvitationCode(code: String) async throws -> InvitationCodeVerificationEntity {
        .init(isVerified: false, trainerName: nil)
    }

    func getTheFirstInvitationCode() async throws -> String { "" }
    func getReissuanceInvitationCode() async throws -> String { "" }

    func getDateSessionList(date: String) async throws -> GetDateSessionListEntity {
        try await getDateSessionListHandler(date)
    }

    func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity {
        .init(
            connectionInfo: .init(
                trainerName: "",
                traineeName: "",
                trainerProfileImageUrl: "",
                traineeProfileImageUrl: ""
            ),
            traineeProfile: .init(
                traineeName: "",
                imageUrl: "",
                age: nil,
                height: nil,
                weight: nil,
                ptGoal: "",
                cautionNote: nil
            )
        )
    }

    func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity] {
        try await getMonthlyLessonListHandler(year, month)
    }

    func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        try await getActiveTraineesListHandler()
    }

    func postLesson(_ entity: PostLessonEntity) async throws {}

    func putCompleteLesson(lessonId: Int) async throws {
        try await putCompleteLessonHandler(lessonId)
    }
}

extension TrainerHomeFeature.Action.View: @retroactive Equatable {
    public static func == (
        lhs: TrainerHomeFeature.Action.View,
        rhs: TrainerHomeFeature.Action.View
    ) -> Bool {
        switch (lhs, rhs) {
        case (.fetchMonthlyLessons(let lhsYear, let lhsMonth), .fetchMonthlyLessons(let rhsYear, let rhsMonth)):
            return lhsYear == rhsYear && lhsMonth == rhsMonth
        case (.updateEvents(let lhsEvents), .updateEvents(let rhsEvents)):
            return lhsEvents == rhsEvents
        case let (
            .settingSessionList(lhsDate, lhsSessions),
            .settingSessionList(rhsDate, rhsSessions)
        ):
            return lhsDate == rhsDate && lhsSessions == rhsSessions
        default:
            return false
        }
    }
}

extension TrainerHomeFeature.Action: @retroactive Equatable {
    public static func == (
        lhs: TrainerHomeFeature.Action,
        rhs: TrainerHomeFeature.Action
    ) -> Bool {
        switch (lhs, rhs) {
        case (.contentLoadFailed, .contentLoadFailed):
            return true
        case (.view(let lhsView), .view(let rhsView)):
            return lhsView == rhsView
        case (.setNavigating(let lhsRoute), .setNavigating(let rhsRoute)):
            switch (lhsRoute, rhsRoute) {
            case (.alarmPage, .alarmPage),
                (.trainerMakeInvitationCodePage, .trainerMakeInvitationCodePage),
                (.checkTrainerInvitationCode, .checkTrainerInvitationCode):
                return true
            case (.addPTSessionPage(let lhsDate), .addPTSessionPage(let rhsDate)):
                return lhsDate == rhsDate
            default:
                return false
            }
        default:
            return false
        }
    }
}

private final class ScreenPerformanceMetricsRecorderSpy: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private let fixedDate: Date
    private var recordedEvents: [ScreenPerformanceMetricEvent] = []

    init(now: Date) {
        self.fixedDate = now
    }

    var recorder: ScreenPerformanceMetricsRecorder {
        .init(now: { [fixedDate] in fixedDate }) { [weak self] event in
            self?.record(event)
        }
    }

    func record(_ event: ScreenPerformanceMetricEvent) {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.append(event)
    }

    func events() -> [ScreenPerformanceMetricEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }
}

private actor TrainerHomeSessionGate {
    private var requestedDates: Set<String> = []
    private var requestWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var responseWaiters: [String: CheckedContinuation<GetDateSessionListEntity, Never>] = [:]

    func response(for date: String) async -> GetDateSessionListEntity {
        requestedDates.insert(date)
        requestWaiters.removeValue(forKey: date)?.forEach { $0.resume() }
        return await withCheckedContinuation { responseWaiters[date] = $0 }
    }

    func waitUntilRequested(_ date: String) async {
        guard !requestedDates.contains(date) else { return }
        await withCheckedContinuation { requestWaiters[date, default: []].append($0) }
    }

    func resume(date: String, with response: GetDateSessionListEntity) {
        responseWaiters.removeValue(forKey: date)?.resume(returning: response)
    }
}

private enum TrainerHomeFeatureTestError: Error {
    case loadFailed
}
