//
//  NetworkServicePolicyTests.swift
//  DataTests
//
//  Created by 박민서 on 12/4/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data

final class NetworkServicePolicyTests: XCTestCase {
    override func tearDown() {
        URLProtocolStub.reset()
        super.tearDown()
    }

    func test_request_retriesThroughPipelineShouldRetry() async throws {
        URLProtocolStub.requestHandler = { request in
            if URLProtocolStub.requestCount < 3 {
                throw URLError(.timedOut)
            }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"value":"ok"}"#.utf8))
        }

        let retryRecorder = RetryRecorder(shouldRetry: true, maxRetryCount: 2)
        let sut = NetworkService(session: URLSession.stubbed, feedbackClient: .init(send: { _ in }))
        let result = try await sut.request(
            TestTarget(interceptors: [
                ResponseValidatorInterceptor(),
                RecordingRetryInterceptor(recorder: retryRecorder)
            ]),
            decodingType: TestResponse.self
        )

        XCTAssertEqual(result.value, "ok")
        XCTAssertEqual(URLProtocolStub.requestCount, 3)
        XCTAssertEqual(retryRecorder.retryCallCount, 2)
    }

    func test_request_keepsProgressVisibleUntilLogicalRequestFinishesAfterRetry() async throws {
        let feedbackEvents: FeedbackEventLog = FeedbackEventLog()
        let feedbackClient = NetworkFeedbackClient(send: { feedbackEvents.append($0) })

        URLProtocolStub.requestHandler = { request in
            if URLProtocolStub.requestCount == 1 {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 500,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (response, Data(#"{"message":"retry"}"#.utf8))
            }

            XCTAssertEqual(feedbackEvents.snapshot, [.showProgress])
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"value":"ok"}"#.utf8))
        }

        let retryRecorder = RetryRecorder(shouldRetry: true, maxRetryCount: 1)
        let sut = NetworkService(session: URLSession.stubbed, feedbackClient: feedbackClient)
        let result = try await sut.request(
            TestTarget(interceptors: [
                ProgressIndicatorInterceptor(feedbackClient: feedbackClient),
                ResponseValidatorInterceptor(),
                RecordingRetryInterceptor(recorder: retryRecorder)
            ]),
            decodingType: TestResponse.self
        )

        XCTAssertEqual(result.value, "ok")
        XCTAssertEqual(URLProtocolStub.requestCount, 2)
        XCTAssertEqual(feedbackEvents.snapshot, [.showProgress, .hideProgress])
    }

    func test_request_whenTransportIsCancelled_finishesProgressWithoutRetryOrErrorToast() async {
        let feedbackEvents: FeedbackEventLog = FeedbackEventLog()
        let feedbackClient = NetworkFeedbackClient(send: { feedbackEvents.append($0) })
        URLProtocolStub.requestHandler = { _ in
            throw URLError(.cancelled)
        }

        let sut = NetworkService(session: URLSession.stubbed, feedbackClient: feedbackClient)

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [
                    ProgressIndicatorInterceptor(feedbackClient: feedbackClient),
                    RetryInterceptor(maxRetryCount: 2)
                ]),
                decodingType: TestResponse.self
            )
            XCTFail("Cancelled transport should throw CancellationError")
        } catch is CancellationError {
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        XCTAssertEqual(URLProtocolStub.requestCount, 1)
        XCTAssertEqual(feedbackEvents.snapshot, [.showProgress, .hideProgress])
    }

    func test_request_whenAdaptFails_finishesProgressBeforeTransportStarts() async {
        let feedbackEvents: FeedbackEventLog = FeedbackEventLog()
        let feedbackClient: NetworkFeedbackClient = NetworkFeedbackClient(
            send: { feedbackEvents.append($0) }
        )
        let sut: NetworkService = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: feedbackClient
        )

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [
                    ProgressIndicatorInterceptor(feedbackClient: feedbackClient),
                    ThrowingAdaptInterceptor()
                ]),
                decodingType: TestResponse.self
            )
            XCTFail("Expected adapt failure")
        } catch {
            XCTAssertTrue(error is AdaptTestError)
        }

        XCTAssertEqual(URLProtocolStub.requestCount, 0)
        XCTAssertEqual(feedbackEvents.snapshot, [.showProgress, .hideProgress])
    }

    func test_request_mapsURLErrorAndPreservesFeedbackPathAfterRetryFailure() async throws {
        var events: [NetworkFeedbackEvent] = []
        let feedbackClient = NetworkFeedbackClient(send: { events.append($0) })

        URLProtocolStub.requestHandler = { _ in
            throw URLError(.notConnectedToInternet)
        }

        let sut = NetworkService(session: URLSession.stubbed, feedbackClient: feedbackClient)

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [
                    ProgressIndicatorInterceptor(feedbackClient: feedbackClient),
                    ResponseValidatorInterceptor(),
                    RetryInterceptor(maxRetryCount: 1)
                ]),
                decodingType: TestResponse.self
            )
            XCTFail("notConnectedToInternet should throw NetworkError.noInternet")
        } catch let error as NetworkError {
            guard case .noInternet = error else { return XCTFail("Expected noInternet, got \(error)") }
        } catch {
            XCTFail("Expected NetworkError, got \(error)")
        }

        XCTAssertEqual(URLProtocolStub.requestCount, 2)
        XCTAssertEqual(events.first, .showProgress)
        XCTAssertTrue(events.contains(.hideProgress))
        XCTAssertTrue(events.contains(.showToast(message: "서버 요청에 실패했어요")))
    }

    func test_request_doesNotRetryWhenPipelineRejectsRetry() async throws {
        URLProtocolStub.requestHandler = { _ in
            throw URLError(.timedOut)
        }

        let retryRecorder = RetryRecorder(shouldRetry: false, maxRetryCount: 2)
        let sut = NetworkService(session: URLSession.stubbed, feedbackClient: .init(send: { _ in }))

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [RecordingRetryInterceptor(recorder: retryRecorder)]),
                decodingType: TestResponse.self
            )
            XCTFail("timedOut should throw NetworkError.timeout")
        } catch let error as NetworkError {
            guard case .timeout = error else { return XCTFail("Expected timeout, got \(error)") }
        } catch {
            XCTFail("Expected NetworkError, got \(error)")
        }

        XCTAssertEqual(URLProtocolStub.requestCount, 1)
        XCTAssertEqual(retryRecorder.retryCallCount, 1)
    }

    func test_request_whenUnauthorizedAndSessionFeedbackSuppressed_emitsNoGlobalFeedback() async throws {
        var events: [NetworkFeedbackEvent] = []
        let feedbackClient = NetworkFeedbackClient(send: { events.append($0) })

        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"message":"세션이 만료되었어요"}"#.utf8))
        }

        let sut = NetworkService(session: URLSession.stubbed, feedbackClient: feedbackClient)

        do {
            _ = try await sut.request(
                TestTarget(
                    interceptors: [ResponseValidatorInterceptor()],
                    unauthorizedFeedbackPolicy: .suppressGlobalSessionExpired
                ),
                decodingType: TestResponse.self
            )
            XCTFail("401 should throw NetworkError.unauthorized")
        } catch let error as NetworkError {
            guard case .unauthorized = error else { return XCTFail("Expected unauthorized, got \(error)") }
        } catch {
            XCTFail("Expected NetworkError, got \(error)")
        }

        XCTAssertTrue(events.isEmpty)
    }

    func test_request_whenUnauthorizedAndSessionFeedbackNotSuppressed_showsSessionExpired() async throws {
        var events: [NetworkFeedbackEvent] = []
        let feedbackClient = NetworkFeedbackClient(send: { events.append($0) })

        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"message":"세션이 만료되었어요"}"#.utf8))
        }

        let sut = NetworkService(session: URLSession.stubbed, feedbackClient: feedbackClient)

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [ResponseValidatorInterceptor()]),
                decodingType: TestResponse.self
            )
            XCTFail("401 should throw NetworkError.unauthorized")
        } catch let error as NetworkError {
            guard case .unauthorized = error else { return XCTFail("Expected unauthorized, got \(error)") }
        } catch {
            XCTFail("Expected NetworkError, got \(error)")
        }

        XCTAssertEqual(events, [.showSessionExpired])
    }

    func test_request_whenSuccess_emitsStartAndSuccessObservation() async throws {
        var observations: [NetworkObservationEvent] = []

        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"value":"ok"}"#.utf8))
        }

        let sut = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in }),
            observabilityClient: .init(emit: { observations.append($0) })
        )

        let result = try await sut.request(
            TestTarget(interceptors: [ResponseValidatorInterceptor()]),
            decodingType: TestResponse.self
        )

        XCTAssertEqual(result.value, "ok")
        XCTAssertEqual(observations.map(\.name), [
            "network.request.start",
            "network.request.success"
        ])
        XCTAssertEqual(observations.first?.attributes, [
            "http.method": "GET",
            "url.host": "example.com",
            "url.path_template": "/network-policy"
        ])
        XCTAssertEqual(observations.last?.attributes["response.body_bytes"], "14")
        XCTAssertEqual(observations.last?.attributes["client.received_body_bytes"], "14")
        XCTAssertEqual(observations.last?.attributes["http.status_code"], "200")
        XCTAssertNotNil(observations.last?.attributes["network.attempt_duration_ms"].flatMap(Double.init))
    }

    func test_request_whenResponseBodyIsMalformed_throwsDecodingError() async throws {
        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data("{invalid".utf8))
        }

        let sut = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in })
        )

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [ResponseValidatorInterceptor()]),
                decodingType: TestResponse.self
            )
            XCTFail("Malformed JSON should throw NetworkError.decodingError")
        } catch let error as NetworkError {
            guard case .decodingError = error else {
                return XCTFail("Expected decodingError, got \(error)")
            }
        } catch {
            XCTFail("Expected NetworkError, got \(error)")
        }
    }

    func test_request_whenEmptyResponseExpected_acceptsEmptyBody() async throws {
        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 204,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data())
        }

        let sut = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in })
        )

        _ = try await sut.request(
            TestTarget(interceptors: [ResponseValidatorInterceptor()]),
            decodingType: EmptyResponse.self
        )
    }

    func test_request_whenObservabilityDisabled_doesNotResolveObservationPath() async throws {
        let observationPathProbe: ObservationPathProbe = ObservationPathProbe()
        URLProtocolStub.requestHandler = { request in
            let response: HTTPURLResponse = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"value":"ok"}"#.utf8))
        }
        let sut: NetworkService = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in }),
            observabilityClient: .noop
        )

        _ = try await sut.request(
            ObservationProbeTarget(probe: observationPathProbe),
            decodingType: TestResponse.self
        )

        XCTAssertEqual(observationPathProbe.resolveCount, 0)
    }

    func test_measurementContext_requiresCompleteValidEnvironment() {
        XCTAssertNil(PerformanceMeasurementContext.resolve(environment: [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "http://fixture.example:3002",
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run-1"
        ]))
        XCTAssertNil(PerformanceMeasurementContext.resolve(environment: [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "not a url",
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run-1",
            "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "cohort-1",
            "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "trainer-home",
            "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "iteration-1"
        ]))

        let context = PerformanceMeasurementContext.resolve(environment: [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "http://fixture.example:3002/",
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run-1",
            "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "cohort-1",
            "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "trainer-home",
            "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "iteration-1"
        ])

        XCTAssertEqual(context?.baseURL.absoluteString, "http://fixture.example:3002")
        XCTAssertEqual(context?.runId, "run-1")
        XCTAssertEqual(context?.cohortId, "cohort-1")
        XCTAssertEqual(context?.flowId, "trainer-home")
        XCTAssertEqual(context?.iterationId, "iteration-1")
    }

    #if !TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    func test_cacheNamespace_defaultBuild_ignoresMeasurementOverride() {
        XCTAssertEqual(
            MeasurementCacheNamespacePolicy.resolve(
                storedSessionId: "stored-session",
                environment: completeMeasurementEnvironment(cacheNamespace: "measurement-cache")
            ),
            "stored-session"
        )
    }

    func test_authPolicy_defaultBuild_preservesStoredSession() {
        XCTAssertEqual(
            PerformanceMeasurementAuthPolicy.resolve(
                storedSessionId: "stored-session",
                environment: completeMeasurementEnvironment(cacheNamespace: "measurement-cache")
            ),
            "stored-session"
        )
    }

    func test_screenCachePolicy_defaultBuild_ignoresMeasurementBypass() {
        var environment: [String: String] = completeMeasurementEnvironment(
            cacheNamespace: "measurement-cache"
        )
        environment["TNT_SCREEN_CACHE_PERFORMANCE_VARIANT"] = "cache-bypass"

        XCTAssertFalse(ScreenCacheMeasurementPolicy.shouldBypassCacheRead(environment: environment))
    }
    #else
    func test_cacheNamespace_measurementBuild_usesIsolatedOverride() {
        XCTAssertEqual(
            MeasurementCacheNamespacePolicy.resolve(
                storedSessionId: nil,
                environment: completeMeasurementEnvironment(cacheNamespace: "measurement-cache")
            ),
            "measurement-cache"
        )
    }

    func test_cacheNamespace_measurementBuild_rejectsPartialContext() {
        var environment: [String: String] = completeMeasurementEnvironment(
            cacheNamespace: "measurement-cache"
        )
        environment.removeValue(forKey: "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID")

        XCTAssertNil(
            MeasurementCacheNamespacePolicy.resolve(
                storedSessionId: nil,
                environment: environment
            )
        )
    }

    func test_authPolicy_measurementBuild_ignoresStoredSession() {
        XCTAssertNil(
            PerformanceMeasurementAuthPolicy.resolve(
                storedSessionId: "stored-session",
                environment: completeMeasurementEnvironment(cacheNamespace: "measurement-cache")
            )
        )
    }

    func test_screenCachePolicy_measurementBuild_acceptsOnlyCompleteBypassVariant() {
        var bypassEnvironment: [String: String] = completeMeasurementEnvironment(
            cacheNamespace: "measurement-cache"
        )
        bypassEnvironment["TNT_SCREEN_CACHE_PERFORMANCE_VARIANT"] = "cache-bypass"
        XCTAssertTrue(
            ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
                environment: bypassEnvironment,
                measuredPhaseActive: true
            )
        )
        XCTAssertFalse(
            ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
                environment: bypassEnvironment,
                measuredPhaseActive: false
            )
        )

        bypassEnvironment["TNT_SCREEN_CACHE_PERFORMANCE_VARIANT"] = "cache-enabled"
        XCTAssertFalse(
            ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
                environment: bypassEnvironment,
                measuredPhaseActive: true
            )
        )

        bypassEnvironment["TNT_SCREEN_CACHE_PERFORMANCE_VARIANT"] = "cache-bypass"
        bypassEnvironment.removeValue(forKey: "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID")
        XCTAssertFalse(
            ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
                environment: bypassEnvironment,
                measuredPhaseActive: true
            )
        )
    }

    func test_screenCachePolicy_measurementBuild_acceptsImageCacheBypassVariant() {
        var environment: [String: String] = completeMeasurementEnvironment(
            cacheNamespace: "measurement-cache"
        )
        environment["TNT_IMAGE_PERFORMANCE_VARIANT"] = "cache-bypass"

        XCTAssertTrue(
            ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
                environment: environment,
                measuredPhaseActive: true
            )
        )

        environment["TNT_IMAGE_PERFORMANCE_VARIANT"] = "cache-enabled"
        XCTAssertFalse(
            ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
                environment: environment,
                measuredPhaseActive: true
            )
        )
    }
    #endif

    #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    func test_measurementBuild_usesFixtureRootForProductTargetFamilies() {
        let environment: [String: String] = [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "http://fixture.example:3002/",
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

        XCTAssertEqual(PerformanceMeasurementContext.current?.baseURL.absoluteString, "http://fixture.example:3002")
        XCTAssertEqual(UserTargetType.getMyPageInfo.baseURL.absoluteString, "http://fixture.example:3002")
        XCTAssertEqual(
            TrainerTargetType.getMonthlyLessonList(year: 2026, month: 7).baseURL.absoluteString,
            "http://fixture.example:3002/trainers"
        )
        XCTAssertEqual(
            TraineeTargetType.getDietRecordDetail(dietId: 101).baseURL.absoluteString,
            "http://fixture.example:3002/trainees"
        )
    }
    #endif

    func test_request_withMeasurementContext_appendsRunIdQueryAndEmitsCorrelation() async throws {
        var observations: [NetworkObservationEvent] = []
        let context = PerformanceMeasurementContext(
            baseURL: URL(string: "http://fixture.example:3002")!,
            runId: "measurement-run",
            cohortId: "screening-trainer-home",
            flowId: "trainer-home",
            iterationId: "trainer-home-01"
        )

        URLProtocolStub.requestHandler = { request in
            let components = try XCTUnwrap(
                URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            )
            XCTAssertEqual(
                components.queryItems?.first(where: { $0.name == "runId" })?.value,
                "measurement-run"
            )
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["X-Fixture-Request-Id": "fixture-request-123"]
            )!
            return (response, Data(#"{"value":"ok"}"#.utf8))
        }

        let sut = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in }),
            observabilityClient: .init(emit: { observations.append($0) }),
            measurementContext: context
        )

        _ = try await sut.request(
            TestTarget(
                interceptors: [ResponseValidatorInterceptor()],
                headers: ["X-Test-Run-Id": "target-run"]
            ),
            decodingType: TestResponse.self
        )

        XCTAssertEqual(observations.map(\.name), [
            "network.request.start",
            "network.request.success"
        ])
        for observation in observations {
            XCTAssertEqual(observation.attributes["measurement.run_id"], "measurement-run")
            XCTAssertEqual(observation.attributes["measurement.cohort_id"], "screening-trainer-home")
            XCTAssertEqual(observation.attributes["measurement.flow_id"], "trainer-home")
            XCTAssertEqual(observation.attributes["measurement.iteration_id"], "trainer-home-01")
        }
        XCTAssertEqual(observations.last?.attributes["fixture.request_id"], "fixture-request-123")
        XCTAssertEqual(observations.last?.attributes["http.status_code"], "200")
        XCTAssertEqual(observations.last?.attributes["response.body_bytes"], "14")
        XCTAssertEqual(observations.last?.attributes["client.received_body_bytes"], "14")
    }

    func test_request_whenFailure_emitsFailureObservationWithErrorKindAndCode() async throws {
        var observations: [NetworkObservationEvent] = []

        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 409,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"message":"이미 연결된 상태예요"}"#.utf8))
        }

        let sut = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in }),
            observabilityClient: .init(emit: { observations.append($0) })
        )

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [ResponseValidatorInterceptor()]),
                decodingType: TestResponse.self
            )
            XCTFail("409 should throw NetworkError.conflict")
        } catch let error as NetworkError {
            guard case .conflict = error else { return XCTFail("Expected conflict, got \(error)") }
        } catch {
            XCTFail("Expected NetworkError, got \(error)")
        }

        XCTAssertEqual(observations.map(\.name), [
            "network.request.start",
            "network.request.failure"
        ])
        XCTAssertEqual(observations.last?.attributes["error.kind"], "conflict")
        XCTAssertEqual(observations.last?.attributes["error.code"], "409")
    }

    func test_request_whenStartObservationFails_preservesRequestSuccess() async throws {
        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"value":"ok"}"#.utf8))
        }

        let sut = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in }),
            observabilityClient: .init(emit: { _ in throw ObservationTestError.emitFailed })
        )

        let result = try await sut.request(
            TestTarget(interceptors: [ResponseValidatorInterceptor()]),
            decodingType: TestResponse.self
        )

        XCTAssertEqual(result.value, "ok")
    }

    func test_request_whenFailureObservationFails_preservesOriginalRequestFailure() async throws {
        URLProtocolStub.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 500,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"message":"서버 오류"}"#.utf8))
        }

        let sut = NetworkService(
            session: URLSession.stubbed,
            feedbackClient: .init(send: { _ in }),
            observabilityClient: .init(emit: { _ in throw ObservationTestError.emitFailed })
        )

        do {
            _ = try await sut.request(
                TestTarget(interceptors: [ResponseValidatorInterceptor()]),
                decodingType: TestResponse.self
            )
            XCTFail("500 should throw NetworkError.serverError")
        } catch let error as NetworkError {
            guard case .serverError = error else {
                return XCTFail("Expected serverError, got \(error)")
            }
        } catch {
            XCTFail("Expected NetworkError, got \(error)")
        }
    }

    func test_observationPathTemplate_masksDynamicSegments() {
        XCTAssertEqual(
            NetworkObservationEventFactory.sanitizedPathTemplate("/invitation-code/verify/ABCD1234"),
            "/invitation-code/verify/{value}"
        )
        XCTAssertEqual(
            NetworkObservationEventFactory.sanitizedPathTemplate("lessons/42/complete"),
            "lessons/{id}/complete"
        )
    }
}

private extension NetworkServicePolicyTests {
    func completeMeasurementEnvironment(cacheNamespace: String) -> [String: String] {
        [
            "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL": "http://fixture.example:3002",
            "TNT_PERFORMANCE_MEASUREMENT_RUN_ID": "run-1",
            "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID": "cohort-1",
            "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID": "trainer-home",
            "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID": "iteration-1",
            "TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE": cacheNamespace
        ]
    }
}

private struct TestResponse: Decodable, Equatable {
    let value: String
}

private struct TestTarget: TargetType {
    let interceptors: [any Interceptor]
    var unauthorizedFeedbackPolicy: UnauthorizedFeedbackPolicy = .showGlobalSessionExpired
    var path: String = "/network-policy"
    var headers: [String: String]? = nil

    var baseURL: URL { URL(string: "https://example.com")! }
    var method: HTTPMethod { .get }
    var task: RequestTask { .requestPlain }
}

private struct ObservationProbeTarget: TargetType {
    let probe: ObservationPathProbe

    var baseURL: URL { URL(string: "https://example.com")! }
    var path: String { "/network-policy" }
    var method: HTTPMethod { .get }
    var task: RequestTask { .requestPlain }
    var observabilityPathTemplate: String { probe.resolve() }
}

private final class ObservationPathProbe {
    private(set) var resolveCount: Int = 0

    func resolve() -> String {
        resolveCount += 1
        return "/network-policy"
    }
}

private enum ObservationTestError: Error {
    case emitFailed
}

private final class FeedbackEventLog {
    private let lock: NSLock = NSLock()
    private var events: [NetworkFeedbackEvent] = []

    var snapshot: [NetworkFeedbackEvent] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }

    func append(_ event: NetworkFeedbackEvent) {
        lock.lock()
        events.append(event)
        lock.unlock()
    }
}

private final class RetryRecorder {
    let shouldRetry: Bool
    let maxRetryCount: Int
    private(set) var retryCallCount = 0

    init(shouldRetry: Bool, maxRetryCount: Int) {
        self.shouldRetry = shouldRetry
        self.maxRetryCount = maxRetryCount
    }

    func record() -> Bool {
        retryCallCount += 1
        return shouldRetry
    }
}

private struct RecordingRetryInterceptor: Interceptor {
    let priority: InterceptorPriority = .lowest
    let recorder: RetryRecorder

    var maxRetryCount: Int? { recorder.maxRetryCount }

    func retry(request: URLRequest, dueTo error: Error, attempt: Int) async throws -> Bool {
        recorder.record()
    }
}

private struct ThrowingAdaptInterceptor: Interceptor {
    let priority: InterceptorPriority = .low

    func adapt(request: URLRequest) async throws -> URLRequest {
        throw AdaptTestError.failed
    }
}

private enum AdaptTestError: Error {
    case failed
}

private final class URLProtocolStub: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    private(set) static var requestCount = 0

    static func reset() {
        requestHandler = nil
        requestCount = 0
    }

    override static func canInit(with request: URLRequest) -> Bool { true }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requestCount += 1

        guard let requestHandler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try requestHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private extension URLSession {
    static var stubbed: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        return URLSession(configuration: configuration)
    }
}
