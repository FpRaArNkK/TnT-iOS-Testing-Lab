//
//  NetworkError.swift
//  Data
//
//  Created by 박민서 on 1/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

/// 네트워크 오류 정의
enum NetworkError: Error {
    
    // MARK: - Client Errors (400 ~ 499)
    case clientError(statusCode: Int, message: String?)
    case badRequest(message: String?)     // 400
    case unauthorized(message: String?)   // 401
    case forbidden(message: String?)      // 403
    case notFound(message: String?)       // 404
    case conflict(message: String?)       // 409

    // MARK: - Server Errors (500 ~ 599)
    case serverError(statusCode: Int, message: String?)

    // MARK: - Connection Errors
    case timeout                // 요청 시간 초과
    case noInternet             // 네트워크 연결 없음

    // MARK: - Parsing Errors
    case decodingError(message: String?)  // 디코딩 실패

    // MARK: - Unknown Errors
    case unknown(statusCode: Int?, message: String?)
}

// MARK: - Read-Only Metadata
extension NetworkError {
    var allowsRepositoryStaleFallback: Bool {
        switch self {
        case .timeout, .noInternet, .serverError:
            return true
        case .clientError,
             .badRequest,
             .unauthorized,
             .forbidden,
             .notFound,
             .conflict,
             .decodingError,
             .unknown:
            return false
        }
    }

    var kind: String {
        switch self {
        case .clientError:
            return "client_error"
        case .badRequest:
            return "bad_request"
        case .unauthorized:
            return "unauthorized"
        case .forbidden:
            return "forbidden"
        case .notFound:
            return "not_found"
        case .conflict:
            return "conflict"
        case .serverError:
            return "server_error"
        case .timeout:
            return "timeout"
        case .noInternet:
            return "no_internet"
        case .decodingError:
            return "decoding_error"
        case .unknown:
            return "unknown"
        }
    }

    var statusCode: Int? {
        switch self {
        case .clientError(let statusCode, _),
             .serverError(let statusCode, _):
            return statusCode
        case .badRequest:
            return 400
        case .unauthorized:
            return 401
        case .forbidden:
            return 403
        case .notFound:
            return 404
        case .conflict:
            return 409
        case .unknown(let statusCode, _):
            return statusCode
        case .timeout, .noInternet, .decodingError:
            return nil
        }
    }

    var message: String? {
        switch self {
        case .clientError(_, let message),
             .badRequest(let message),
             .unauthorized(let message),
             .forbidden(let message),
             .notFound(let message),
             .conflict(let message),
             .serverError(_, let message),
             .decodingError(let message),
             .unknown(_, let message):
            return message
        case .timeout, .noInternet:
            return nil
        }
    }
}

extension Error {
    var allowsRepositoryStaleFallback: Bool {
        if let networkError: NetworkError = self as? NetworkError {
            return networkError.allowsRepositoryStaleFallback
        }

        guard let urlError: URLError = URLError.resolve(from: self) else {
            return false
        }

        switch urlError.code {
        case .timedOut, .notConnectedToInternet, .networkConnectionLost:
            return true
        default:
            return false
        }
    }
}

// MARK: - HTTP Status Mapping
extension NetworkError {
    static func from(statusCode: Int, message: String?) -> NetworkError {
        switch statusCode {
        case 400:
            return .badRequest(message: message)
        case 401:
            return .unauthorized(message: message)
        case 403:
            return .forbidden(message: message)
        case 404:
            return .notFound(message: message)
        case 409:
            return .conflict(message: message)
        case 400..<500:
            return .clientError(statusCode: statusCode, message: message)
        case 500..<600:
            return .serverError(statusCode: statusCode, message: message)
        default:
            return .unknown(statusCode: statusCode, message: message)
        }
    }
}

// MARK: - URL Error Mapping
extension NetworkError {
    static func from(urlError: URLError) -> NetworkError {
        switch urlError.code {
        case .timedOut:
            return .timeout
        case .notConnectedToInternet, .networkConnectionLost:
            return .noInternet
        default:
            return .unknown(statusCode: nil, message: urlError.localizedDescription)
        }
    }
}

// MARK: - URL Error Resolution
extension URLError {
    static func resolve(from error: Error) -> URLError? {
        if let urlError = error as? URLError {
            return urlError
        }

        let nsError: NSError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return URLError(URLError.Code(rawValue: nsError.code))
        }

        if let underlyingError = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            return resolve(from: underlyingError)
        }

        return nil
    }
}

// MARK: - Error Description
extension NetworkError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .clientError(let statusCode, let message),
             .serverError(let statusCode, let message):
            return "[\(statusCode)] \(message ?? "오류 발생")"
        case .badRequest(let message):
            return "[400] \(message ?? "잘못된 요청입니다.")"
        case .unauthorized(let message):
            return "[401] \(message ?? "인증이 필요합니다.")"
        case .forbidden(let message):
            return "[403] \(message ?? "권한이 없습니다.")"
        case .notFound(let message):
            return "[404] \(message ?? "요청한 리소스를 찾을 수 없습니다.")"
        case .conflict(let message):
            return "[409] \(message ?? "요청이 충돌되었습니다.")"
        case .timeout:
            return "요청 시간이 초과되었습니다."
        case .noInternet:
            return "네트워크 연결이 없습니다."
        case .decodingError(let message):
            return "디코딩 실패: \(message ?? "JSON 변환 오류")"
        case .unknown(let statusCode, let message):
            return "[\(statusCode ?? 0)] \(message ?? "알 수 없는 오류 발생")"
        }
    }
    
    /// UI 표시 여부
    var isUIToastError: Bool {
        switch self {
        case .notFound, .conflict:
            return true
        default:
            return false
        }
    }
}
