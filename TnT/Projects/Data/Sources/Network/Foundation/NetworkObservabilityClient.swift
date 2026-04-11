//
//  NetworkObservabilityClient.swift
//  Data
//
//  Created by 박민서 on 12/4/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

#if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
import os
#endif

struct NetworkObservationEvent: Equatable {
    let name: String
    let attributes: [String: String]
}

struct NetworkObservabilityClient {
    let isEnabled: Bool
    private let emitEvent: (NetworkObservationEvent) throws -> Void

    init(
        isEnabled: Bool = true,
        emit: @escaping (NetworkObservationEvent) throws -> Void
    ) {
        self.isEnabled = isEnabled
        self.emitEvent = emit
    }

    func emit(_ event: NetworkObservationEvent) throws {
        guard isEnabled else { return }
        try emitEvent(event)
    }

    static let noop: NetworkObservabilityClient = .init(
        isEnabled: false,
        emit: { _ in }
    )
    static var performanceIfEnabled: NetworkObservabilityClient {
        guard PerformanceMetricLog.isEnabled else { return .noop }

        return .init { event in
            PerformanceMetricLog.emit(
                kind: "network",
                name: event.name,
                attributes: event.attributes
            )
        }
    }
}

struct NetworkSuccessObservation {
    let request: URLRequest
    let response: HTTPURLResponse?
    let responseBytes: Int
    let attemptDurationMilliseconds: Int
    let measurementContext: PerformanceMeasurementContext?
}

struct RepositoryCacheMetricEvent: Equatable, Sendable {
    let repository: String
    let cacheKey: String
    let outcome: String
}

struct RepositoryCacheMetricsRecorder: Sendable {
    private let isEnabled: Bool
    private let recordEvent: @Sendable (RepositoryCacheMetricEvent) -> Void

    init(
        isEnabled: Bool = true,
        record: @escaping @Sendable (RepositoryCacheMetricEvent) -> Void
    ) {
        self.isEnabled = isEnabled
        self.recordEvent = record
    }

    func record(_ event: RepositoryCacheMetricEvent) {
        guard isEnabled else { return }
        recordEvent(event)
    }

    static let noop: RepositoryCacheMetricsRecorder = .init(
        isEnabled: false,
        record: { _ in }
    )
    static var performanceIfEnabled: RepositoryCacheMetricsRecorder {
        guard PerformanceMetricLog.isEnabled else { return .noop }

        return .init { event in
            PerformanceMetricLog.emit(
                kind: "repository_cache",
                name: event.outcome,
                attributes: [
                    "repository": event.repository,
                    "cache.key": event.cacheKey,
                    "cache.outcome": event.outcome
                ]
            )
            #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
            RepositoryCachePerformanceSignpost.record(event)
            #endif
        }
    }
}

#if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
private enum RepositoryCachePerformanceSignpost {
    private static let log: OSLog = OSLog(
        subsystem: "com.parkminseo.TnTTestingLab",
        category: .pointsOfInterest
    )

    static func record(_ event: RepositoryCacheMetricEvent) {
        os_signpost(
            .event,
            log: log,
            name: "RepositoryCacheOutcome",
            "repository=%{public}@ cache_key=%{public}@ outcome=%{public}@ run_id=%{public}@",
            event.repository as NSString,
            event.cacheKey as NSString,
            event.outcome as NSString,
            ProcessInfo.processInfo.environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"] as NSString? ?? "missing"
        )
    }
}
#endif

enum NetworkObservationEventFactory {
    static func start(
        target: TargetType,
        request: URLRequest,
        measurementContext: PerformanceMeasurementContext?
    ) -> NetworkObservationEvent {
        NetworkObservationEvent(
            name: "network.request.start",
            attributes: requestAttributes(
                target: target,
                requestURL: request.url,
                measurementContext: measurementContext
            )
        )
    }

    static func success(
        target: TargetType,
        result: NetworkSuccessObservation
    ) -> NetworkObservationEvent {
        var attributes: [String: String] = requestAttributes(
            target: target,
            requestURL: result.request.url,
            measurementContext: result.measurementContext
        )
        attributes["response.body_bytes"] = String(result.responseBytes)
        attributes["client.received_body_bytes"] = String(result.responseBytes)
        attributes["network.attempt_duration_ms"] = String(result.attemptDurationMilliseconds)
        if let response: HTTPURLResponse = result.response {
            attributes["http.status_code"] = String(response.statusCode)
            if let requestId: String = response.value(forHTTPHeaderField: "X-Fixture-Request-Id") {
                attributes["fixture.request_id"] = requestId
            }
        }

        return NetworkObservationEvent(
            name: "network.request.success",
            attributes: attributes
        )
    }

    static func failure(
        target: TargetType,
        error: NetworkError,
        measurementContext: PerformanceMeasurementContext?
    ) -> NetworkObservationEvent {
        var attributes: [String: String] = requestAttributes(
            target: target,
            requestURL: nil,
            measurementContext: measurementContext
        )
        attributes["error.kind"] = error.kind

        if let statusCode: Int = error.statusCode {
            attributes["error.code"] = String(statusCode)
        }

        return NetworkObservationEvent(
            name: "network.request.failure",
            attributes: attributes
        )
    }

    static func requestAttributes(
        target: TargetType,
        requestURL: URL?,
        measurementContext: PerformanceMeasurementContext?
    ) -> [String: String] {
        var attributes: [String: String] = [
            "http.method": target.method.rawValue,
            "url.host": requestURL?.host ?? target.baseURL.host ?? "",
            "url.path_template": sanitizedPathTemplate(target.observabilityPathTemplate)
        ]
        measurementContext?.observationAttributes.forEach { key, value in
            attributes[key] = value
        }
        return attributes
    }

    static func sanitizedPathTemplate(_ path: String) -> String {
        let hasLeadingSlash: Bool = path.hasPrefix("/")
        let segments: [String] = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { segment in
                sanitize(segment: String(segment))
            }

        let joinedPath: String = segments.joined(separator: "/")
        return hasLeadingSlash ? "/\(joinedPath)" : joinedPath
    }

    private static func sanitize(segment: String) -> String {
        if Int(segment) != nil {
            return "{id}"
        }

        if segment.contains(where: { $0.isNumber }) {
            return "{value}"
        }

        return segment
    }
}

private enum PerformanceMetricLog {
    private static let argumentName: String = "-TNTPerformanceMetrics"
    private static let environmentName: String = "TNT_PERFORMANCE_METRICS"

    static func emit(kind: String, name: String, attributes: [String: String]) {
        guard isEnabled else { return }

        var payload: [String: Any] = [
            "kind": kind,
            "name": name,
            "timestamp": ISO8601DateFormatter().string(from: Date())
        ]
        attributes.forEach { payload[$0.key] = $0.value }

        guard JSONSerialization.isValidJSONObject(payload),
              let data: Data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json: String = String(data: data, encoding: .utf8) else {
            return
        }

        print("TNT_PERF \(json)")
    }

    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(argumentName)
        || ProcessInfo.processInfo.environment[environmentName] == "1"
    }
}
