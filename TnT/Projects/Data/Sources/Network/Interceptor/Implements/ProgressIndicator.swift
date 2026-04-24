//
//  ProgressIndicator.swift
//  Data
//
//  Created by 박민서 on 2/9/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct ProgressIndicatorInterceptor: Interceptor {
    let priority: InterceptorPriority = .normal
    let feedbackClient: NetworkFeedbackClient

    init(feedbackClient: NetworkFeedbackClient = .live) {
        self.feedbackClient = feedbackClient
    }
    
    func requestDidBegin() {
        feedbackClient.send(.showProgress)
    }

    func requestDidFinish() {
        feedbackClient.send(.hideProgress)
    }
}
