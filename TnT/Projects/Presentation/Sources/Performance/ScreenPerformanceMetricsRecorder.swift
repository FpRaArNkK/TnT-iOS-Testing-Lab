//
//  ScreenPerformanceMetricsRecorder.swift
//  Presentation
//
//  Created by 박민서 on 3/17/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import ComposableArchitecture

public struct ScreenPerformanceMetricEvent: Equatable, Sendable {
    public let screen: String
    public let marker: String
    public let timestamp: Date

    public init(screen: String, marker: String, timestamp: Date) {
        self.screen = screen
        self.marker = marker
        self.timestamp = timestamp
    }
}

public struct ScreenPerformanceMetricsRecorder: Sendable {
    private let now: @Sendable () -> Date
    private let record: @Sendable (ScreenPerformanceMetricEvent) -> Void

    public init(
        now: @escaping @Sendable () -> Date = { Date() },
        record: @escaping @Sendable (ScreenPerformanceMetricEvent) -> Void
    ) {
        self.now = now
        self.record = record
    }

    public func mark(screen: String, marker: String) {
        record(
            .init(
                screen: screen,
                marker: marker,
                timestamp: now()
            )
        )
    }

    public static let noop: ScreenPerformanceMetricsRecorder = .init(record: { _ in })
    public static let performanceIfEnabled: ScreenPerformanceMetricsRecorder = .init { event in
        PerformanceMetricLog.emit(
            kind: "screen",
            name: event.marker,
            attributes: [
                "screen": event.screen,
                "screen.marker": event.marker,
                "screen.timestamp": ISO8601DateFormatter().string(from: event.timestamp)
            ]
        )
    }
}

private enum ScreenPerformanceMetricsRecorderKey: DependencyKey {
    static let liveValue: ScreenPerformanceMetricsRecorder = .performanceIfEnabled
    static let testValue: ScreenPerformanceMetricsRecorder = .noop
}

public extension DependencyValues {
    var screenPerformanceMetricsRecorder: ScreenPerformanceMetricsRecorder {
        get { self[ScreenPerformanceMetricsRecorderKey.self] }
        set { self[ScreenPerformanceMetricsRecorderKey.self] = newValue }
    }
}

enum PerformanceMetricLog {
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
