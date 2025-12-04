//
//  Retry.swift
//  Data
//
//  Created by 박민서 on 1/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

/// 네트워크 요청 재시도를 처리하는 인터셉터
struct RetryInterceptor: Interceptor {
    let priority: InterceptorPriority = .lowest
    let maxRetryCount: Int?
    
    // 재시도가 필요한 네트워크 오류 목록
    let retryableErrors: Set<URLError.Code> = [
        .timedOut,
        .networkConnectionLost,
        .cannotFindHost,
        .cannotConnectToHost,
        .notConnectedToInternet
    ]
    
    /// 초기화 메서드
    /// - Parameter maxRetryCount: 최대 재시도 횟수 (기본값: 3)
    init(maxRetryCount: Int = 3) {
        self.maxRetryCount = maxRetryCount
    }
    
    func retry(request: URLRequest, dueTo error: Error, attempt: Int) async throws -> Bool {
        guard let maxRetryCount, attempt < maxRetryCount else { return false }

        if let urlError = URLError.resolve(from: error) {
            return retryableErrors.contains(urlError.code)
        }

        if let networkError = error as? NetworkError {
            switch networkError {
            case .timeout, .noInternet:
                return true
            default:
                return false
            }
        }

        return false
    }
}

// MARK: Hashable & Equatable
extension RetryInterceptor {
    func hash(into hasher: inout Hasher) {
        hasher.combine(String(describing: type(of: self)))
        hasher.combine(maxRetryCount)
    }
    
    static func == (lhs: RetryInterceptor, rhs: RetryInterceptor) -> Bool {
        return String(describing: type(of: lhs)) == String(describing: type(of: rhs)) &&
        lhs.maxRetryCount == rhs.maxRetryCount
    }
}
