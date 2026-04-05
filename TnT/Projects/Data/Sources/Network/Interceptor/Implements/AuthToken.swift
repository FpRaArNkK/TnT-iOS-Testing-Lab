//
//  AuthToken.swift
//  Data
//
//  Created by 박민서 on 1/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import Dependencies

/// 네트워크 요청에 인증 정보를 추가하는 인터셉터
struct AuthTokenInterceptor: Interceptor {
    let priority: InterceptorPriority = .highest
    let sessionTokenClient: SessionTokenClient

    init(sessionTokenClient: SessionTokenClient = .live) {
        self.sessionTokenClient = sessionTokenClient
    }

    func adapt(request: URLRequest) async throws -> URLRequest {
        var request: URLRequest = request
        #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
        // 성능 측정 run은 fixture server만 호출하므로 실제 세션 저장소와 Authorization header를 건드리지 않습니다.
        if PerformanceMeasurementContext.resolve(environment: ProcessInfo.processInfo.environment) != nil {
            return request
        }
        #endif

        let storedSessionId: String? = try sessionTokenClient.readSessionId()
        guard let sessionId: String = PerformanceMeasurementAuthPolicy.resolve(
            storedSessionId: storedSessionId,
            environment: ProcessInfo.processInfo.environment
        ) else {
            return request
        }
        request.setValue("SESSION-ID \(sessionId)", forHTTPHeaderField: "Authorization")
        return request
    }
}

enum PerformanceMeasurementAuthPolicy {
    static func resolve(
        storedSessionId: String?,
        environment: [String: String]
    ) -> String? {
        #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
        if PerformanceMeasurementContext.resolve(environment: environment) != nil {
            return nil
        }
        #endif

        guard let sessionId: String = storedSessionId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !sessionId.isEmpty else {
            return nil
        }
        return sessionId
    }
}

struct SessionTokenClient {
    let readSessionId: () throws -> String?

    static let live: SessionTokenClient = .init(
        readSessionId: {
            try SessionIdStorageClient.live.read()
        }
    )
}
