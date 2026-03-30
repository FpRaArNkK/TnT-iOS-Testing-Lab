//
//  TrainerRepositoryImpl.swift
//  Data
//
//  Created by 박민서 on 1/26/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import Dependencies

import Domain

/// 트레이너 관련 네트워크 요청을 처리하는 TrainerRepository 구현체
public struct TrainerRepositoryImpl: TrainerRepository {
    
    private let networkService: any NetworkServing
    private let cacheStore: any TrainerDomainCacheStoring
    private let sessionTokenClient: SessionTokenClient
    private let cacheMetricsRecorder: RepositoryCacheMetricsRecorder
    private let sessionCacheClient: SessionDomainCacheClient
    private let cacheFreshTimeInterval: TimeInterval
    private let cacheStaleFallbackTimeInterval: TimeInterval
    
    public init() {
        self.init(
            networkService: NetworkService.shared,
            cacheStore: TrainerDomainCacheStore.live,
            sessionTokenClient: .live,
            cacheMetricsRecorder: .performanceIfEnabled,
            sessionCacheClient: .live
        )
    }

    init(
        networkService: any NetworkServing,
        cacheStore: any TrainerDomainCacheStoring = TrainerDomainCacheStore.live,
        sessionTokenClient: SessionTokenClient = .live,
        cacheMetricsRecorder: RepositoryCacheMetricsRecorder = .noop,
        sessionCacheClient: SessionDomainCacheClient = .noop,
        cacheFreshTimeInterval: TimeInterval = 60 * 5,
        cacheStaleFallbackTimeInterval: TimeInterval = 60 * 60 * 24
    ) {
        self.networkService = networkService
        self.cacheStore = cacheStore
        self.sessionTokenClient = sessionTokenClient
        self.cacheMetricsRecorder = cacheMetricsRecorder
        self.sessionCacheClient = sessionCacheClient
        self.cacheFreshTimeInterval = cacheFreshTimeInterval
        self.cacheStaleFallbackTimeInterval = cacheStaleFallbackTimeInterval
    }
    
    public func getVerifyInvitationCode(code: String) async throws -> InvitationCodeVerificationEntity {
        let response: GetVerifyInvitationCodeResDTO = try await networkService.request(
            TrainerTargetType.getVerifyInvitationCode(code: code),
            decodingType: GetVerifyInvitationCodeResDTO.self
        )
        return response.toEntity()
    }
    
    public func getTheFirstInvitationCode() async throws -> String {
        let response: InvitationCodeResponseDTO = try await networkService.request(
            TrainerTargetType.getFirstInvitationCode,
            decodingType: InvitationCodeResponseDTO.self
        )
        return response.invitationCode
    }
    
    public func getReissuanceInvitationCode() async throws -> String {
        let response: InvitationCodeResponseDTO = try await networkService.request(
            TrainerTargetType.putReissuanceInvitationCode,
            decodingType: InvitationCodeResponseDTO.self
        )
        return response.invitationCode
    }
    
    public func getDateSessionList(date: String) async throws -> GetDateSessionListEntity {
        let namespace: String? = cacheNamespace
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if let namespace,
           let cached: GetDateSessionListEntity = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadDateSessionList(
                    namespace: namespace,
                    date: date,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("trainer.date_session_list", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric("trainer.date_session_list", outcome: namespace == nil ? "bypass" : "fresh_miss")

        do {
            let response: GetDateSessionListDTO = try await networkService.request(
                TrainerTargetType.getDateLessonList(date: date),
                decodingType: GetDateSessionListDTO.self
            )
            let entity: GetDateSessionListEntity = response.toEntity()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveDateSessionList(
                        entity,
                        namespace: namespace,
                        date: date
                    )
                }
            }
            recordCacheMetric("trainer.date_session_list", outcome: "network_refresh")
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: GetDateSessionListEntity = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadDateSessionList(
                        namespace: namespace,
                        date: date,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("trainer.date_session_list", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
    
    public func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity] {
        let namespace: String? = cacheNamespace
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if let namespace,
           let cached: [DailyLessonCountEntity] = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadMonthlyLessonList(
                    namespace: namespace,
                    year: year,
                    month: month,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("trainer.monthly_lesson_list", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric("trainer.monthly_lesson_list", outcome: namespace == nil ? "bypass" : "fresh_miss")

        do {
            let response: GetMonthlyLessonListResDTO = try await networkService.request(
                TrainerTargetType.getMonthlyLessonList(year: year, month: month),
                decodingType: GetMonthlyLessonListResDTO.self
            )
            let entity: [DailyLessonCountEntity] = response.toEntity()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveMonthlyLessonList(
                        entity,
                        namespace: namespace,
                        year: year,
                        month: month
                    )
                }
            }
            recordCacheMetric("trainer.monthly_lesson_list", outcome: "network_refresh")
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: [DailyLessonCountEntity] = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadMonthlyLessonList(
                        namespace: namespace,
                        year: year,
                        month: month,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("trainer.monthly_lesson_list", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
    
    public func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity {
        let namespace: String? = cacheNamespace
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if let namespace,
           let cached: ConnectedTraineeInfoEntity = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadConnectedTraineeInfo(
                    namespace: namespace,
                    trainerId: trainerId,
                    traineeId: traineeId,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("trainer.connected_trainee_info", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric("trainer.connected_trainee_info", outcome: namespace == nil ? "bypass" : "fresh_miss")

        do {
            let response: GetConnectedTraineeInfoResponseDTO = try await networkService.request(
                TrainerTargetType.getConnectedTraineeInfo(trainerId: trainerId, traineeId: traineeId),
                decodingType: GetConnectedTraineeInfoResponseDTO.self
            )
            let entity: ConnectedTraineeInfoEntity = response.toEntity()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveConnectedTraineeInfo(
                        entity,
                        namespace: namespace,
                        trainerId: trainerId,
                        traineeId: traineeId
                    )
                }
            }
            recordCacheMetric("trainer.connected_trainee_info", outcome: "network_refresh")
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: ConnectedTraineeInfoEntity = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadConnectedTraineeInfo(
                        namespace: namespace,
                        trainerId: trainerId,
                        traineeId: traineeId,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("trainer.connected_trainee_info", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
    
    public func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        let namespace: String? = cacheNamespace
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if let namespace,
           let cached: GetActiveTraineesListResEntity = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadActiveTraineesList(
                    namespace: namespace,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("trainer.active_trainees_list", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric("trainer.active_trainees_list", outcome: namespace == nil ? "bypass" : "fresh_miss")

        do {
            let response: GetActiveTraineesListResDTO = try await networkService.request(
                TrainerTargetType.getActiveTraineesList,
                decodingType: GetActiveTraineesListResDTO.self
            )
            let entity: GetActiveTraineesListResEntity = response.toEntity()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveActiveTraineesList(entity, namespace: namespace)
                }
            }
            recordCacheMetric("trainer.active_trainees_list", outcome: "network_refresh")
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: GetActiveTraineesListResEntity = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadActiveTraineesList(
                        namespace: namespace,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("trainer.active_trainees_list", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
    
    public func postLesson(_ entity: PostLessonEntity) async throws {
        let _: EmptyResponse = try await networkService.request(
            TrainerTargetType.postLesson(entity: entity),
            decodingType: EmptyResponse.self
        )
        if let namespace: String = cacheNamespace {
            try await sessionCacheClient.clear(namespace: namespace, scope: .trainer) {
                try await cacheStore.clear(namespace: namespace)
            }
        }
    }
    
    public func putCompleteLesson(lessonId: Int) async throws {
        let _: EmptyResponse = try await networkService.request(
            TrainerTargetType.putCompleteLesson(lessonId: lessonId),
            decodingType: EmptyResponse.self
        )
        if let namespace: String = cacheNamespace {
            try await sessionCacheClient.clear(namespace: namespace, scope: .trainer) {
                try await cacheStore.clear(namespace: namespace)
            }
        }
    }
}

private extension TrainerRepositoryImpl {
    func recordCacheMetric(_ cacheKey: String, outcome: String) {
        cacheMetricsRecorder.record(
            .init(
                repository: "TrainerRepository",
                cacheKey: cacheKey,
                outcome: outcome
            )
        )
    }

    var cacheNamespace: String? {
        let storedSessionId: String? = try? sessionTokenClient.readSessionId()
        return MeasurementCacheNamespacePolicy.resolve(
            storedSessionId: storedSessionId,
            environment: ProcessInfo.processInfo.environment
        )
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
