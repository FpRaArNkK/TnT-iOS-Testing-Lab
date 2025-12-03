//
//  NetworkFeedbackClient.swift
//  Data
//
//  Created by 박민서 on 11/22/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

enum NetworkFeedbackEvent: Equatable {
    case showProgress
    case hideProgress
    case showSessionExpired
    case showToast(message: String)
}

struct NetworkFeedbackClient {
    let send: (NetworkFeedbackEvent) -> Void

    static let live: NetworkFeedbackClient = .init(
        send: { event in
            switch event {
            case .showProgress:
                NotificationCenter.default.postProgress(visible: true)
            case .hideProgress:
                NotificationCenter.default.postProgress(visible: false)
            case .showSessionExpired:
                NotificationCenter.default.postSessionExpired()
            case .showToast(let message):
                NotificationCenter.default.post(
                    toast: .init(
                        presentType: .text("⚠"),
                        message: message
                    )
                )
            }
        }
    )
}

enum NetworkErrorFeedbackPolicy {
    static func events(
        for error: NetworkError,
        unauthorizedPolicy: UnauthorizedFeedbackPolicy = .showGlobalSessionExpired
    ) -> [NetworkFeedbackEvent] {
        var events: [NetworkFeedbackEvent] = [.hideProgress]

        switch error {
        case .unauthorized where unauthorizedPolicy == .suppressGlobalSessionExpired:
            break
        case .unauthorized:
            events.append(.showSessionExpired)
        case .notFound(let message), .conflict(let message):
            events.append(.showToast(message: message ?? ""))
        default:
            events.append(.showToast(message: "서버 요청에 실패했어요"))
        }

        return events
    }
}
