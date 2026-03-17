//
//  NetworkObservabilityClient.swift
//  Data
//
//  Created by 박민서 on 12/4/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct NetworkObservationEvent: Equatable {
    let name: String
    let attributes: [String: String]
}

struct NetworkObservabilityClient {
    let emit: (NetworkObservationEvent) throws -> Void

    static let noop: NetworkObservabilityClient = .init(emit: { _ in })
    static let performanceIfEnabled: NetworkObservabilityClient = .init { event in
        PerformanceMetricLog.emit(
            kind: "network",
            name: event.name,
            attributes: event.attributes
        )
    }
}

struct RepositoryCacheMetricEvent: Equatable, Sendable {
    let repository: String
    let cacheKey: String
    let outcome: String
}

struct RepositoryCacheMetricsRecorder: Sendable {
    let record: @Sendable (RepositoryCacheMetricEvent) -> Void

    static let noop: RepositoryCacheMetricsRecorder = .init(record: { _ in })
    static let performanceIfEnabled: RepositoryCacheMetricsRecorder = .init { event in
        PerformanceMetricLog.emit(
            kind: "repository_cache",
            name: event.outcome,
            attributes: [
                "repository": event.repository,
                "cache.key": event.cacheKey,
                "cache.outcome": event.outcome
            ]
        )
    }
}

enum NetworkObservationEventFactory {
    static func start(target: TargetType) -> NetworkObservationEvent {
        NetworkObservationEvent(
            name: "network.request.start",
            attributes: requestAttributes(target: target)
        )
    }

    static func success(target: TargetType, responseBytes: Int? = nil) -> NetworkObservationEvent {
        var attributes: [String: String] = requestAttributes(target: target)
        if let responseBytes {
            attributes["response.body_bytes"] = String(responseBytes)
        }

        return NetworkObservationEvent(
            name: "network.request.success",
            attributes: attributes
        )
    }

    static func failure(target: TargetType, error: NetworkError) -> NetworkObservationEvent {
        var attributes: [String: String] = requestAttributes(target: target)
        attributes["error.kind"] = error.kind

        if let statusCode: Int = error.statusCode {
            attributes["error.code"] = String(statusCode)
        }

        return NetworkObservationEvent(
            name: "network.request.failure",
            attributes: attributes
        )
    }

    static func requestAttributes(target: TargetType) -> [String: String] {
        [
            "http.method": target.method.rawValue,
            "url.host": target.baseURL.host ?? "",
            "url.path_template": sanitizedPathTemplate(target.path)
        ]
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

    private static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(argumentName)
        || ProcessInfo.processInfo.environment[environmentName] == "1"
    }
}
