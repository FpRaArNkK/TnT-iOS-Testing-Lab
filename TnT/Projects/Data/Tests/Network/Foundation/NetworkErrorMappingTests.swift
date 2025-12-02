//
//  NetworkErrorMappingTests.swift
//  DataTests
//
//  Created by 박민서 on 12/2/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data

final class NetworkErrorMappingTests: XCTestCase {
    func test_httpStatusMapping_keepsProductPolicyBuckets() {
        assert(NetworkError.from(statusCode: 401, message: "expired"), isUnauthorizedWith: "expired")
        assert(NetworkError.from(statusCode: 409, message: "conflict"), isConflictWith: "conflict")
        assert(NetworkError.from(statusCode: 422, message: "invalid"), isClientErrorWithStatusCode: 422, message: "invalid")
        assert(NetworkError.from(statusCode: 500, message: "server"), isServerErrorWithStatusCode: 500, message: "server")
        assert(NetworkError.from(statusCode: 302, message: "redirect"), isUnknownWithStatusCode: 302, message: "redirect")
    }

    func test_metadataAccessors_exposeObservationAndFeedbackAttributes() {
        let cases: [MetadataExpectation] = [
            .init(error: .unauthorized(message: "expired"), kind: "unauthorized", statusCode: 401, message: "expired"),
            .init(error: .conflict(message: "conflict"), kind: "conflict", statusCode: 409, message: "conflict"),
            .init(error: .clientError(statusCode: 422, message: "invalid"), kind: "client_error", statusCode: 422, message: "invalid"),
            .init(error: .serverError(statusCode: 500, message: "server"), kind: "server_error", statusCode: 500, message: "server"),
            .init(error: .timeout, kind: "timeout", statusCode: nil, message: nil),
            .init(error: .noInternet, kind: "no_internet", statusCode: nil, message: nil),
            .init(error: .unknown(statusCode: nil, message: "fallback"), kind: "unknown", statusCode: nil, message: "fallback")
        ]

        for expectation in cases {
            XCTAssertEqual(expectation.error.kind, expectation.kind)
            XCTAssertEqual(expectation.error.statusCode, expectation.statusCode)
            XCTAssertEqual(expectation.error.message, expectation.message)
        }
    }

    func test_urlErrorMapping_keepsTransportPolicyBuckets() {
        assert(NetworkError.from(urlError: URLError(.timedOut)), isTimeout: true)
        assert(NetworkError.from(urlError: URLError(.notConnectedToInternet)), isNoInternet: true)
        assert(
            NetworkError.from(urlError: URLError(.cannotConnectToHost)),
            isUnknownWithStatusCode: nil,
            message: URLError(.cannotConnectToHost).localizedDescription
        )
    }
}

private struct MetadataExpectation {
    let error: NetworkError
    let kind: String
    let statusCode: Int?
    let message: String?
}

private extension NetworkErrorMappingTests {
    func assert(_ error: NetworkError, isUnauthorizedWith expectedMessage: String, file: StaticString = #filePath, line: UInt = #line) {
        guard case .unauthorized(let message) = error else { return XCTFail("Expected unauthorized, got \(error)", file: file, line: line) }
        XCTAssertEqual(message, expectedMessage, file: file, line: line)
    }

    func assert(_ error: NetworkError, isConflictWith expectedMessage: String, file: StaticString = #filePath, line: UInt = #line) {
        guard case .conflict(let message) = error else { return XCTFail("Expected conflict, got \(error)", file: file, line: line) }
        XCTAssertEqual(message, expectedMessage, file: file, line: line)
    }

    func assert(
        _ error: NetworkError,
        isClientErrorWithStatusCode expectedStatusCode: Int,
        message expectedMessage: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard case .clientError(let statusCode, let message) = error else { return XCTFail("Expected clientError, got \(error)", file: file, line: line) }
        XCTAssertEqual(statusCode, expectedStatusCode, file: file, line: line)
        XCTAssertEqual(message, expectedMessage, file: file, line: line)
    }

    func assert(
        _ error: NetworkError,
        isServerErrorWithStatusCode expectedStatusCode: Int,
        message expectedMessage: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard case .serverError(let statusCode, let message) = error else { return XCTFail("Expected serverError, got \(error)", file: file, line: line) }
        XCTAssertEqual(statusCode, expectedStatusCode, file: file, line: line)
        XCTAssertEqual(message, expectedMessage, file: file, line: line)
    }

    func assert(
        _ error: NetworkError,
        isUnknownWithStatusCode expectedStatusCode: Int?,
        message expectedMessage: String?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard case .unknown(let statusCode, let message) = error else { return XCTFail("Expected unknown, got \(error)", file: file, line: line) }
        XCTAssertEqual(statusCode, expectedStatusCode, file: file, line: line)
        XCTAssertEqual(message, expectedMessage, file: file, line: line)
    }

    func assert(_ error: NetworkError, isTimeout: Bool, file: StaticString = #filePath, line: UInt = #line) {
        guard case .timeout = error else { return XCTFail("Expected timeout, got \(error)", file: file, line: line) }
    }

    func assert(_ error: NetworkError, isNoInternet: Bool, file: StaticString = #filePath, line: UInt = #line) {
        guard case .noInternet = error else { return XCTFail("Expected noInternet, got \(error)", file: file, line: line) }
    }
}
