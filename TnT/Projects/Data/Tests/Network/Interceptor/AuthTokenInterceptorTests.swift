//
//  AuthTokenInterceptorTests.swift
//  DataTests
//
//  Created by 박민서 on 11/22/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data

final class AuthTokenInterceptorTests: XCTestCase {
    #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    func test_adapt_doesNotReadSession_whenMeasurementContextIsComplete() async throws {
        let environment: [String: String] = [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "http://fixture.example:3002",
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run-1",
            "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "cohort-1",
            "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "trainer-home",
            "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "iteration-1"
        ]
        environment.forEach { key, value in
            setenv(key, value, 1)
        }
        defer {
            environment.keys.forEach { key in
                unsetenv(key)
            }
        }

        var didReadSession: Bool = false
        let interceptor: AuthTokenInterceptor = AuthTokenInterceptor(
            sessionTokenClient: .init(
                readSessionId: {
                    didReadSession = true
                    throw NSError(domain: "AuthTokenInterceptorTests", code: -1)
                }
            )
        )
        let request: URLRequest = URLRequest(url: try XCTUnwrap(URL(string: "https://example.com")))

        let adaptedRequest: URLRequest = try await interceptor.adapt(request: request)

        XCTAssertFalse(didReadSession)
        XCTAssertNil(adaptedRequest.value(forHTTPHeaderField: "Authorization"))
    }
    #endif

    func test_adapt_doesNotAddAuthorizationHeader_whenSessionIdIsMissing() async throws {
        let interceptor: AuthTokenInterceptor = AuthTokenInterceptor(
            sessionTokenClient: .init(
                readSessionId: { nil }
            )
        )
        let request: URLRequest = URLRequest(url: try XCTUnwrap(URL(string: "https://example.com")))

        let adaptedRequest: URLRequest = try await interceptor.adapt(request: request)

        XCTAssertNil(adaptedRequest.value(forHTTPHeaderField: "Authorization"))
    }

    func test_adapt_rethrowsSessionReadError_whenSessionIdReadFails() async throws {
        let expectedError: NSError = NSError(domain: "AuthTokenInterceptorTests", code: -1)
        let interceptor: AuthTokenInterceptor = AuthTokenInterceptor(
            sessionTokenClient: .init(
                readSessionId: {
                    throw expectedError
                }
            )
        )
        let request: URLRequest = URLRequest(url: try XCTUnwrap(URL(string: "https://example.com")))

        do {
            _ = try await interceptor.adapt(request: request)
            XCTFail("Expected session read error to be rethrown")
        } catch {
            XCTAssertEqual(error as NSError, expectedError)
        }
    }

    func test_adapt_addsAuthorizationHeader_whenSessionIdExists() async throws {
        let interceptor: AuthTokenInterceptor = AuthTokenInterceptor(
            sessionTokenClient: .init(
                readSessionId: { "session-123" }
            )
        )
        let request: URLRequest = URLRequest(url: try XCTUnwrap(URL(string: "https://example.com")))

        let adaptedRequest: URLRequest = try await interceptor.adapt(request: request)

        XCTAssertEqual(
            adaptedRequest.value(forHTTPHeaderField: "Authorization"),
            "SESSION-ID session-123"
        )
    }
}
