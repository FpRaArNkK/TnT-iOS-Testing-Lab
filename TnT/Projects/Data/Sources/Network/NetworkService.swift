//
//  NetworkService.swift
//  Data
//
//  Created by 박민서 on 1/21/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

protocol NetworkServing {
    func request<T: Decodable>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T
}

/// 네트워크 요청을 처리하는 서비스 클래스
public final class NetworkService {
    
    public static let shared: NetworkService = NetworkService()
    
    private let session: URLSession
    private let feedbackClient: NetworkFeedbackClient
    private let observabilityClient: NetworkObservabilityClient
    private let measurementContext: PerformanceMeasurementContext?
    
    /// 초기화 메서드 내부 제한
    init(
        session: URLSession = .shared,
        feedbackClient: NetworkFeedbackClient = .live,
        observabilityClient: NetworkObservabilityClient = .performanceIfEnabled,
        measurementContext: PerformanceMeasurementContext? = .current
    ) {
        self.session = session
        self.feedbackClient = feedbackClient
        self.observabilityClient = observabilityClient
        self.measurementContext = measurementContext
    }
    
    /// 일반적인 네트워크 요청 처리 메서드
    /// - Parameters:
    ///   - target: TargetType으로 정의된 요청 정보
    ///   - decodingType: 디코딩할 타입
    /// - Returns: 디코딩된 결과를 포함한 Result 타입
    func request<T: Decodable>(
        _ target: TargetType,
        decodingType: T.Type
    ) async throws -> T {
        let pipeline: InterceptorPipeline = InterceptorPipeline(interceptors: target.interceptors)
        do {
            // URL Request 생성
            var request: URLRequest = try buildRequest(from: target)
            pipeline.requestDidBegin()
            defer { pipeline.requestDidFinish() }
            request = try await pipeline.adapt(request)
            emitObservation(NetworkObservationEventFactory.start(
                target: target,
                request: request,
                measurementContext: measurementContext
            ))
            
            // Request 수행
            let transportResponse: NetworkTransportResponse = try await executeRequest(
                request,
                pipeline: pipeline
            )
            
            // Data 디코딩
            let result: T = try decodeData(transportResponse.data, as: decodingType)
            emitObservation(NetworkObservationEventFactory.success(
                target: target,
                result: NetworkSuccessObservation(
                    request: request,
                    response: transportResponse.response,
                    responseBytes: transportResponse.data.count,
                    attemptDurationMilliseconds: transportResponse.attemptDurationMilliseconds,
                    measurementContext: measurementContext
                )
            ))
            return result
        } catch let error as NetworkError {
            emitObservation(NetworkObservationEventFactory.failure(
                target: target,
                error: error,
                measurementContext: measurementContext
            ))
            for event in NetworkErrorFeedbackPolicy.events(
                for: error,
                unauthorizedPolicy: target.unauthorizedFeedbackPolicy
            ) {
                feedbackClient.send(event)
            }
            throw error
        }
    }
}

extension NetworkService: NetworkServing {}

private extension NetworkService {
    func emitObservation(_ event: @autoclosure () -> NetworkObservationEvent) {
        guard observabilityClient.isEnabled else { return }

        do {
            try observabilityClient.emit(event())
        } catch {
            return
        }
    }
}

// MARK: - Private Helper Methods
private extension NetworkService {
    /// URLRequest 생성
    func buildRequest(from target: TargetType) throws -> URLRequest {
        let url: URL = target.baseURL.appendingPathComponent(target.path)
        var request: URLRequest = URLRequest(url: url)
        request.httpMethod = target.method.rawValue
        target.headers?.forEach { (key, value) in
            request.setValue(value, forHTTPHeaderField: key)
        }
        request = try target.task.configureURLRequest(request)
        if let measurementContext: PerformanceMeasurementContext,
           let requestURL: URL = request.url,
           var components: URLComponents = URLComponents(
               url: requestURL,
               resolvingAgainstBaseURL: false
           ) {
            var queryItems: [URLQueryItem] = components.queryItems ?? []
            queryItems.removeAll { $0.name == "runId" }
            queryItems.append(URLQueryItem(name: "runId", value: measurementContext.runId))
            components.queryItems = queryItems
            request.url = components.url
        }
        return request
    }
    
    /// 요청 실행 및 재시도 처리
    func executeRequest(
        _ request: URLRequest,
        pipeline: InterceptorPipeline
    ) async throws -> NetworkTransportResponse {
        let maxRetryCount: Int = pipeline.getMaxRetryCount() ?? 0
        return try await performRequestWithRetry(
            request: request,
            pipeline: pipeline,
            maxRetryCount: maxRetryCount
        ) {
            let startedAt: TimeInterval = Date.timeIntervalSinceReferenceDate
            let (data, response): (Data, URLResponse) = try await session.data(for: request)
            let durationMilliseconds: Int = max(
                0,
                Int((Date.timeIntervalSinceReferenceDate - startedAt) * 1_000)
            )
            try await pipeline.validate(response, data: data)
            return NetworkTransportResponse(
                data: data,
                response: response as? HTTPURLResponse,
                attemptDurationMilliseconds: durationMilliseconds
            )
        }
    }
    
    /// 재시도 로직 처리
    func performRequestWithRetry<T>(
        request: URLRequest,
        pipeline: InterceptorPipeline,
        maxRetryCount: Int,
        _ operation: () async throws -> T
    ) async throws -> T {
        var attempt: Int = 0

        while true {
            do {
                return try await operation()
            } catch {
                let mappedError: Error = mapTransportErrorIfNeeded(error)

                guard attempt < maxRetryCount else {
                    throw mappedError
                }

                let shouldRetry: Bool = try await pipeline.shouldRetry(
                    request,
                    dueTo: error,
                    attempt: attempt
                )

                guard shouldRetry else {
                    throw mappedError
                }

                try await Task.sleep(nanoseconds: retryDelayNanoseconds(for: attempt))
                attempt += 1
            }
        }
    }

    func mapTransportErrorIfNeeded(_ error: Error) -> Error {
        if let urlError = URLError.resolve(from: error) {
            if urlError.code == .cancelled {
                return CancellationError()
            }
            return NetworkError.from(urlError: urlError)
        }
        return error
    }

    func retryDelayNanoseconds(for attempt: Int) -> UInt64 {
        UInt64(pow(2.0, Double(attempt + 1)) * 100_000_000)
    }
    
    /// JSON 데이터 디코딩
    func decodeData<T: Decodable>(_ data: Data, as type: T.Type) throws -> T {
        // 빈 데이터인 경우 EmptyResponse 타입으로 처리
        if data.isEmpty, let emptyValue = EmptyResponse() as? T { return emptyValue }
        
        do {
            return try JSONDecoder(setting: .defaultSetting).decode(T.self, from: data)
        } catch let decodingError as DecodingError {
            throw NetworkError.decodingError(message: decodingError.localizedDescription)
        }
    }
}

private struct NetworkTransportResponse {
    let data: Data
    let response: HTTPURLResponse?
    let attemptDurationMilliseconds: Int
}
