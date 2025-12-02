//
//  ResponseValidator.swift
//  Data
//
//  Created by 박민서 on 1/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct ResponseValidatorInterceptor: Interceptor {
    let priority: InterceptorPriority = .normal

    func validate(response: URLResponse, data: Data) async throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.unknown(statusCode: nil, message: "Invalid response")
        }

        let statusCode: Int = httpResponse.statusCode
        switch statusCode {
        case 200..<300:
            return
        default:
            try throwError(with: data, statusCode: statusCode)
        }
    }
    
    private func throwError(with data: Data, statusCode: Int) throws {
        let message: String? = ErrorMessageExtractor.extract(from: data, statusCode: statusCode)
        throw NetworkError.from(statusCode: statusCode, message: message)
    }
}

// MARK: - Error Message Extraction
private enum ErrorMessageExtractor {
    static func extract(from data: Data, statusCode: Int) -> String? {
        if let message = decode(PrimaryEnvelope.self, from: data, keyPath: \.message) {
            return message
        }

        if let message = decode(NestedErrorEnvelope.self, from: data, keyPath: \.error.message) {
            return message
        }

        if let detail = decode(NestedErrorEnvelope.self, from: data, keyPath: \.error.detail) {
            return detail
        }

        if let body = rawBodyString(from: data) {
            return body
        }

        return "HTTP \(statusCode) Error"
    }

    private static func decode<T: Decodable>(
        _ type: T.Type,
        from data: Data,
        keyPath: KeyPath<T, String?>
    ) -> String? {
        guard let decoded = try? JSONDecoder().decode(type, from: data) else {
            return nil
        }
        return decoded[keyPath: keyPath]?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
    }

    private static func rawBodyString(from data: Data) -> String? {
        String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nonEmpty
    }
}

private struct PrimaryEnvelope: Decodable {
    let message: String?
}

private struct NestedErrorEnvelope: Decodable {
    let error: ErrorPayload
}

private struct ErrorPayload: Decodable {
    let message: String?
    let detail: String?
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
