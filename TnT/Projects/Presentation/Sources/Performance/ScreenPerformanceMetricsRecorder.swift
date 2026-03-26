//
//  ScreenPerformanceMetricsRecorder.swift
//  Presentation
//
//  Created by 박민서 on 3/17/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import ComposableArchitecture
import UIKit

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
    private let isEnabled: Bool
    private let now: @Sendable () -> Date
    private let record: @Sendable (ScreenPerformanceMetricEvent) -> Void

    public init(
        isEnabled: Bool = true,
        now: @escaping @Sendable () -> Date = { Date() },
        record: @escaping @Sendable (ScreenPerformanceMetricEvent) -> Void
    ) {
        self.isEnabled = isEnabled
        self.now = now
        self.record = record
    }

    public func mark(screen: String, marker: String) {
        guard isEnabled else { return }

        record(
            .init(
                screen: screen,
                marker: marker,
                timestamp: now()
            )
        )
    }

    public static let noop: ScreenPerformanceMetricsRecorder = .init(
        isEnabled: false,
        record: { _ in }
    )
    public static var performanceIfEnabled: ScreenPerformanceMetricsRecorder {
        guard PerformanceMetricLog.isEnabled else { return .noop }

        return .init { event in
            let deviceState: PerformanceDeviceStateSnapshot = .capture()
            var attributes: [String: String] = [
                "screen": event.screen,
                "screen.marker": event.marker,
                "screen.timestamp": ISO8601DateFormatter().string(from: event.timestamp),
                "screen.timestamp_ms": String(
                    PerformanceMetricTimestamp.millisecondsSince1970(event.timestamp)
                ),
                "device.thermal_state": deviceState.thermalState
            ]
            if let batteryPercent: Int = deviceState.batteryPercent {
                attributes["device.battery_percent"] = String(batteryPercent)
            }
            PerformanceMetricLog.emit(
                kind: "screen",
                name: event.marker,
                attributes: attributes
            )
        }
    }
}

enum PerformanceMetricTimestamp {
    static func millisecondsSince1970(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1_000).rounded())
    }
}

struct PerformanceDeviceStateSnapshot {
    let batteryPercent: Int?
    let thermalState: String

    static func capture() -> PerformanceDeviceStateSnapshot {
        let device: UIDevice = .current
        device.isBatteryMonitoringEnabled = true
        return .init(
            batteryPercent: batteryPercent(level: device.batteryLevel),
            thermalState: thermalStateName(ProcessInfo.processInfo.thermalState)
        )
    }

    static func batteryPercent(level: Float) -> Int? {
        guard (0...1).contains(level) else { return nil }
        return Int((level * 100).rounded())
    }

    static func thermalStateName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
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

    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(argumentName)
        || ProcessInfo.processInfo.environment[environmentName] == "1"
    }
}
