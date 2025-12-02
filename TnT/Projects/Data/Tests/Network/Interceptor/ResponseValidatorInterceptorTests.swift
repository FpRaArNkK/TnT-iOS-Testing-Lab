//
//  ResponseValidatorInterceptorTests.swift
//  DataTests
//
//  Created by 박민서 on 12/2/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data

final class ResponseValidatorInterceptorTests: XCTestCase {
    func test_validate_usesPrimaryMessageEnvelope() async throws {
        let sut = ResponseValidatorInterceptor()
        let response = makeHTTPResponse(statusCode: 401)
        let body = Data(#"{"message":"Invalid token"}"#.utf8)

        do {
            try await sut.validate(response: response, data: body)
            XCTFail("401 response should throw unauthorized")
        } catch let error as NetworkError {
            guard case .unauthorized(let message) = error else { return XCTFail("Expected unauthorized, got \(error)") }
            XCTAssertEqual(message, "Invalid token")
        }
    }

    func test_validate_usesNestedErrorMessageBeforeDetail() async throws {
        let sut = ResponseValidatorInterceptor()
        let response = makeHTTPResponse(statusCode: 403)
        let body = Data(#"{"error":{"message":"No permission","detail":"Access denied"}}"#.utf8)

        do {
            try await sut.validate(response: response, data: body)
            XCTFail("403 response should throw forbidden")
        } catch let error as NetworkError {
            guard case .forbidden(let message) = error else { return XCTFail("Expected forbidden, got \(error)") }
            XCTAssertEqual(message, "No permission")
        }
    }

    func test_validate_usesNestedErrorDetailWhenMessageIsMissing() async throws {
        let sut = ResponseValidatorInterceptor()
        let response = makeHTTPResponse(statusCode: 403)
        let body = Data(#"{"error":{"detail":"Access denied"}}"#.utf8)

        do {
            try await sut.validate(response: response, data: body)
            XCTFail("403 response should throw forbidden")
        } catch let error as NetworkError {
            guard case .forbidden(let message) = error else { return XCTFail("Expected forbidden, got \(error)") }
            XCTAssertEqual(message, "Access denied")
        }
    }

    func test_validate_usesRawBodyFallback() async throws {
        let sut = ResponseValidatorInterceptor()
        let response = makeHTTPResponse(statusCode: 500)
        let body = Data("temporary outage".utf8)

        do {
            try await sut.validate(response: response, data: body)
            XCTFail("500 response should throw serverError")
        } catch let error as NetworkError {
            guard case .serverError(let statusCode, let message) = error else { return XCTFail("Expected serverError, got \(error)") }
            XCTAssertEqual(statusCode, 500)
            XCTAssertEqual(message, "temporary outage")
        }
    }

    func test_validate_usesHTTPStatusFallbackWhenBodyIsEmpty() async throws {
        let sut = ResponseValidatorInterceptor()
        let response = makeHTTPResponse(statusCode: 422)

        do {
            try await sut.validate(response: response, data: Data())
            XCTFail("422 response should throw clientError")
        } catch let error as NetworkError {
            guard case .clientError(let statusCode, let message) = error else { return XCTFail("Expected clientError, got \(error)") }
            XCTAssertEqual(statusCode, 422)
            XCTAssertEqual(message, "HTTP 422 Error")
        }
    }

    private func makeHTTPResponse(statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
    }
}
