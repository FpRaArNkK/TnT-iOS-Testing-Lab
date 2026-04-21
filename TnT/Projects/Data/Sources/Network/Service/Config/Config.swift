//
//  Config.swift
//  Data
//
//  Created by 박민서 on 1/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct PerformanceMeasurementContext: Equatable {
    static let environmentKeys: [String] = [
        "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL",
        "TNT_PERFORMANCE_MEASUREMENT_RUN_ID",
        "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID",
        "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID",
        "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID"
    ]

    let baseURL: URL
    let runId: String
    let cohortId: String
    let flowId: String
    let iterationId: String

    static func resolve(environment: [String: String]) -> PerformanceMeasurementContext? {
        guard let baseURL: URL = normalizedBaseURL(environment["TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL"]),
              let runId: String = nonempty(environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"]),
              let cohortId: String = nonempty(environment["TNT_PERFORMANCE_MEASUREMENT_COHORT_ID"]),
              let flowId: String = nonempty(environment["TNT_PERFORMANCE_MEASUREMENT_FLOW_ID"]),
              let iterationId: String = nonempty(environment["TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID"]) else {
            return nil
        }

        return PerformanceMeasurementContext(
            baseURL: baseURL,
            runId: runId,
            cohortId: cohortId,
            flowId: flowId,
            iterationId: iterationId
        )
    }

    static var current: PerformanceMeasurementContext? {
        #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
        let environment: [String: String] = ProcessInfo.processInfo.environment
        let measurementRequested: Bool = environmentKeys.contains { environment[$0] != nil }
        guard measurementRequested else { return nil }
        guard let context: PerformanceMeasurementContext = resolve(environment: environment) else {
            preconditionFailure("Performance measurement requires a valid base URL, run, cohort, flow, and iteration identity")
        }
        return context
        #else
        return nil
        #endif
    }

    var observationAttributes: [String: String] {
        [
            "measurement.run_id": runId,
            "measurement.cohort_id": cohortId,
            "measurement.flow_id": flowId,
            "measurement.iteration_id": iterationId
        ]
    }

    private static func normalizedBaseURL(_ rawValue: String?) -> URL? {
        guard var value: String = nonempty(rawValue) else { return nil }
        while value.hasSuffix("/") {
            value.removeLast()
        }

        guard let components: URLComponents = URLComponents(string: value),
              let scheme: String = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host?.isEmpty == false,
              components.query == nil,
              components.fragment == nil else {
            return nil
        }
        return components.url
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let value: String,
              value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return nil
        }
        return value
    }
}

enum MeasurementCacheNamespacePolicy {
    private static let namespaceKey: String = "TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE"

    static func resolve(
        storedSessionId: String?,
        environment: [String: String]
    ) -> String? {
        #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
        if PerformanceMeasurementContext.resolve(environment: environment) != nil,
           let measurementNamespace: String = normalized(environment[namespaceKey]) {
            return measurementNamespace
        }
        #endif

        return normalized(storedSessionId)
    }

    private static func normalized(_ value: String?) -> String? {
        guard let normalizedValue: String = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !normalizedValue.isEmpty else {
            return nil
        }
        return normalizedValue
    }
}

enum ScreenCacheMeasurementPolicy {
    #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
    private static let variantKey: String = "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT"
    private static let imageVariantKey: String = "TNT_IMAGE_PERFORMANCE_VARIANT"
    private static let cacheBypassVariant: String = "cache-bypass"
    private static let measuredPhaseActiveKey: String =
        "TNT_SCREEN_CACHE_PERFORMANCE_MEASURED_PHASE_ACTIVE"

    static func shouldBypassCacheRead(
        environment: [String: String],
        measuredPhaseActive: Bool = UserDefaults.standard.bool(
            forKey: measuredPhaseActiveKey
        )
    ) -> Bool {
        guard PerformanceMeasurementContext.resolve(environment: environment) != nil else {
            return false
        }
        return measuredPhaseActive
            && (
                environment[variantKey] == cacheBypassVariant
                || environment[imageVariantKey] == cacheBypassVariant
            )
    }
    #else
    static func shouldBypassCacheRead(
        environment: [String: String],
        measuredPhaseActive: Bool = false
    ) -> Bool {
        return false
    }
    #endif
}

/// Network 모듈에서 사용되는 환경 변수(Config)들을 관리하는 구조체
/// - Info.plist에 설정된 값을 가져와 활용
struct Config {
    /// 개발 서버의 API Base URL
    static let apiBaseUrlDev: String = {
        if let measurementContext: PerformanceMeasurementContext = PerformanceMeasurementContext.current {
            return measurementContext.baseURL.absoluteString
        }

        guard let url = Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL_DEV") as? String else {
            fatalError("🚨 API_BASE_URL_DEV가 Info.plist에서 설정되지 않았습니다!")
        }
        return url
    }()
    
    /// 카카오 로그인에 사용되는 네이티브 앱 키
    static let kakaoNativeAppKey: String = {
        guard let url = Bundle.main.object(forInfoDictionaryKey: "KAKAO_NATIVE_APP_KEY") as? String else {
            fatalError("🚨 KAKAO_NATIVE_APP_KEY가 Info.plist에서 설정되지 않았습니다!")
        }
        return url
    }()
}
