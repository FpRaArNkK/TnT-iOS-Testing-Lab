//
//  ScreenCacheManualRecordingState.swift
//  Presentation
//
//  Created by 박민서 on 7/8/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

#if TNT_PERFORMANCE_VARIANTS
enum ScreenCacheManualDecision: Equatable, Sendable {
    case prepareHomeReentry
    case homeReentryReady
    case prepareDietDetail
    case completeDiet(imageSucceeded: Bool)
}

struct ScreenCacheManualState: Sendable {
    private enum Step: Sendable {
        case waitingInitialHome
        case waitingManualMyPage
        case preparingMeasuredHome
        case waitingMeasuredHome
        case waitingMeasuredDiet
        case complete
    }

    private struct HomeGate: Sendable {
        var appeared: Bool = false
        var activeDatesReady: Bool = false
        var contentReady: Bool = false
        var dietIDs: Set<Int> = []

        var isReady: Bool {
            appeared && activeDatesReady && contentReady
        }
    }

    private struct DietGate: Sendable {
        var appeared: Bool = false
        var contentReady: Bool = false
        var imageTerminal: Bool = false
        var imageSucceeded: Bool = false

        var isReady: Bool {
            appeared && contentReady && imageTerminal
        }
    }

    private let dietID: Int
    private var step: Step = .waitingInitialHome
    private var homeGate: HomeGate = .init()
    private var dietGate: DietGate = .init()

    init(dietID: Int) {
        self.dietID = dietID
    }

    mutating func consume(
        _ event: ScreenUseCasePerformanceEvent
    ) -> [ScreenCacheManualDecision] {
        updateGates(event)

        switch step {
        case .waitingInitialHome:
            guard homeGate.isReady, homeGate.dietIDs.contains(dietID) else {
                return []
            }
            step = .waitingManualMyPage
            return []

        case .waitingManualMyPage:
            guard event == .myPageAppeared else { return [] }
            step = .preparingMeasuredHome
            return [.prepareHomeReentry]

        case .preparingMeasuredHome:
            guard event == .manualHomeReentryPrepared else { return [] }
            homeGate = .init()
            step = .waitingMeasuredHome
            return [.homeReentryReady]

        case .waitingMeasuredHome:
            guard homeGate.isReady, homeGate.dietIDs.contains(dietID) else {
                return []
            }
            dietGate = .init()
            step = .waitingMeasuredDiet
            return [.prepareDietDetail]

        case .waitingMeasuredDiet:
            guard dietGate.isReady else { return [] }
            step = .complete
            return [.completeDiet(imageSucceeded: dietGate.imageSucceeded)]

        case .complete:
            return []
        }
    }

    private mutating func updateGates(_ event: ScreenUseCasePerformanceEvent) {
        switch event {
        case .homeAppeared:
            homeGate.appeared = true
        case .homeActiveDatesReady:
            homeGate.activeDatesReady = true
        case .homeContentReady(let dietIDs):
            homeGate.contentReady = true
            homeGate.dietIDs = dietIDs
        case .dietAppeared:
            dietGate.appeared = true
        case .dietContentReady:
            dietGate.contentReady = true
        case .dietImageTerminal(let succeeded):
            dietGate.imageTerminal = true
            dietGate.imageSucceeded = succeeded
        case .myPageAppeared,
             .myPageContentReady,
             .myPageImageTerminal,
             .dietDisappeared,
             .manualHomeReentryPrepared:
            break
        }
    }
}
#endif
