//
//  InterceptorPipelineTests.swift
//  DataTests
//
//  Created by 박민서 on 4/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest

@testable import Data

final class InterceptorPipelineTests: XCTestCase {
    func test_adapt_executesEachUniqueInterceptorInPriorityOrder() async throws {
        let recorder: PipelineEventRecorder = .init()
        let normal: PipelineRecordingInterceptor = .init(id: "normal", priority: .normal, recorder: recorder)
        let pipeline: InterceptorPipeline = .init(interceptors: [
            PipelineRecordingInterceptor(id: "low", priority: .low, recorder: recorder),
            normal,
            PipelineRecordingInterceptor(id: "highest", priority: .highest, recorder: recorder),
            normal
        ])

        _ = try await pipeline.adapt(URLRequest(url: try XCTUnwrap(URL(string: "https://example.com"))))

        XCTAssertEqual(recorder.events, ["adapt:highest", "adapt:normal", "adapt:low"])
    }

    func test_adapt_retainsSameTypeInterceptorsWithDifferentConfiguration() async throws {
        let recorder: PipelineEventRecorder = .init()
        let pipeline: InterceptorPipeline = .init(interceptors: [
            PipelineRecordingInterceptor(id: "first", priority: .normal, recorder: recorder),
            PipelineRecordingInterceptor(id: "second", priority: .normal, recorder: recorder)
        ])

        _ = try await pipeline.adapt(URLRequest(url: try XCTUnwrap(URL(string: "https://example.com"))))

        XCTAssertEqual(recorder.events, ["adapt:first", "adapt:second"])
    }

    func test_adapt_stopsAfterFirstFailure() async throws {
        let recorder: PipelineEventRecorder = .init()
        let pipeline: InterceptorPipeline = .init(interceptors: [
            PipelineRecordingInterceptor(id: "failing", priority: .high, recorder: recorder, adaptError: .adapt),
            PipelineRecordingInterceptor(id: "later", priority: .low, recorder: recorder)
        ])

        do {
            _ = try await pipeline.adapt(URLRequest(url: try XCTUnwrap(URL(string: "https://example.com"))))
            XCTFail("Expected adapt failure")
        } catch {
            XCTAssertEqual(error as? PipelineTestError, .adapt)
        }
        XCTAssertEqual(recorder.events, ["adapt:failing"])
    }

    func test_validate_stopsAfterFirstFailure() async throws {
        let recorder: PipelineEventRecorder = .init()
        let pipeline: InterceptorPipeline = .init(interceptors: [
            PipelineRecordingInterceptor(
                id: "failing",
                priority: .high,
                recorder: recorder,
                validationError: .validation
            ),
            PipelineRecordingInterceptor(id: "later", priority: .low, recorder: recorder)
        ])
        let response: HTTPURLResponse = try XCTUnwrap(
            HTTPURLResponse(
                url: try XCTUnwrap(URL(string: "https://example.com")),
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )
        )

        do {
            try await pipeline.validate(response, data: Data())
            XCTFail("Expected validation failure")
        } catch {
            XCTAssertEqual(error as? PipelineTestError, .validation)
        }
        XCTAssertEqual(recorder.events, ["validate:failing"])
    }

    func test_shouldRetry_stopsAfterFirstInterceptorThatAcceptsRetry() async throws {
        let recorder: PipelineEventRecorder = .init()
        let pipeline: InterceptorPipeline = .init(interceptors: [
            PipelineRecordingInterceptor(id: "decline", priority: .high, recorder: recorder),
            PipelineRecordingInterceptor(id: "accept", priority: .normal, recorder: recorder, shouldRetry: true),
            PipelineRecordingInterceptor(id: "later", priority: .low, recorder: recorder, shouldRetry: true)
        ])
        let request: URLRequest = .init(url: try XCTUnwrap(URL(string: "https://example.com")))

        let result: Bool = try await pipeline.shouldRetry(request, dueTo: PipelineTestError.transport, attempt: 1)

        XCTAssertTrue(result)
        XCTAssertEqual(recorder.events, ["retry:decline", "retry:accept"])
    }

    func test_lifecycleHooksAndRetryLimit_followPipelineOrder() {
        let recorder: PipelineEventRecorder = .init()
        let pipeline: InterceptorPipeline = .init(interceptors: [
            PipelineRecordingInterceptor(id: "low", priority: .low, maxRetryCount: 1, recorder: recorder),
            PipelineRecordingInterceptor(id: "high", priority: .high, maxRetryCount: 3, recorder: recorder)
        ])

        pipeline.requestDidBegin()
        pipeline.requestDidFinish()

        XCTAssertEqual(
            recorder.events,
            ["begin:high", "begin:low", "finish:high", "finish:low"]
        )
        XCTAssertEqual(pipeline.getMaxRetryCount(), 3)
    }
}

private enum PipelineTestError: Error, Equatable {
    case adapt
    case validation
    case transport
}

private final class PipelineEventRecorder: NSObject {
    private(set) var events: [String] = []

    func record(_ event: String) {
        events.append(event)
    }
}

private struct PipelineRecordingInterceptor: Interceptor {
    let id: String
    let priority: InterceptorPriority
    let maxRetryCount: Int?
    let recorder: PipelineEventRecorder
    let adaptError: PipelineTestError?
    let validationError: PipelineTestError?
    let shouldRetry: Bool

    init(
        id: String,
        priority: InterceptorPriority,
        maxRetryCount: Int? = nil,
        recorder: PipelineEventRecorder,
        adaptError: PipelineTestError? = nil,
        validationError: PipelineTestError? = nil,
        shouldRetry: Bool = false
    ) {
        self.id = id
        self.priority = priority
        self.maxRetryCount = maxRetryCount
        self.recorder = recorder
        self.adaptError = adaptError
        self.validationError = validationError
        self.shouldRetry = shouldRetry
    }

    func requestDidBegin() {
        recorder.record("begin:\(id)")
    }

    func adapt(request: URLRequest) async throws -> URLRequest {
        recorder.record("adapt:\(id)")
        if let adaptError { throw adaptError }
        return request
    }

    func validate(response: URLResponse, data: Data) async throws {
        recorder.record("validate:\(id)")
        if let validationError { throw validationError }
    }

    func retry(request: URLRequest, dueTo error: Error, attempt: Int) async throws -> Bool {
        recorder.record("retry:\(id)")
        return shouldRetry
    }

    func requestDidFinish() {
        recorder.record("finish:\(id)")
    }
}
