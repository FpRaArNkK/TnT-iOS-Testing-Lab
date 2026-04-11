//
//  TraineeRepositoryImpl.swift
//  Data
//
//  Created by 박민서 on 1/27/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import Dependencies

import Domain

struct PostConnectTrainerResponseDTO: Decodable {
    let trainerName: String
    let traineeName: String
    let trainerProfileImageUrl: String
    let traineeProfileImageUrl: String

    func toEntity() -> ConnectionInfoEntity {
        .init(
            trainerName: trainerName,
            traineeName: traineeName,
            trainerProfileImageUrl: trainerProfileImageUrl,
            traineeProfileImageUrl: traineeProfileImageUrl
        )
    }
}

/// 트레이니 관련 네트워크 요청을 처리하는 TraineeRepository 구현체
public struct TraineeRepositoryImpl: TraineeRepository {
    private let networkService: any NetworkServing
    private let cacheStore: any TraineeDomainCacheStoring
    private let sessionTokenClient: SessionTokenClient
    private let cacheMetricsRecorder: RepositoryCacheMetricsRecorder
    private let sessionCacheClient: SessionDomainCacheClient
    private let cacheFreshTimeInterval: TimeInterval
    private let cacheStaleFallbackTimeInterval: TimeInterval
    private let cachePolicyEnvironment: @Sendable () -> [String: String]
    
    public init() {
        self.init(
            networkService: NetworkService.shared,
            cacheStore: TraineeDomainCacheStore.live,
            sessionTokenClient: .live,
            cacheMetricsRecorder: .performanceIfEnabled,
            sessionCacheClient: .live
        )
    }

    init(
        networkService: any NetworkServing,
        cacheStore: any TraineeDomainCacheStoring = TraineeDomainCacheStore.live,
        sessionTokenClient: SessionTokenClient = .live,
        cacheMetricsRecorder: RepositoryCacheMetricsRecorder = .noop,
        sessionCacheClient: SessionDomainCacheClient = .noop,
        cacheFreshTimeInterval: TimeInterval = 60 * 5,
        cacheStaleFallbackTimeInterval: TimeInterval = 60 * 60 * 24,
        cachePolicyEnvironment: @escaping @Sendable () -> [String: String] = {
            ProcessInfo.processInfo.environment
        }
    ) {
        self.networkService = networkService
        self.cacheStore = cacheStore
        self.sessionTokenClient = sessionTokenClient
        self.cacheMetricsRecorder = cacheMetricsRecorder
        self.sessionCacheClient = sessionCacheClient
        self.cacheFreshTimeInterval = cacheFreshTimeInterval
        self.cacheStaleFallbackTimeInterval = cacheStaleFallbackTimeInterval
        self.cachePolicyEnvironment = cachePolicyEnvironment
    }
    
    public func postConnectTrainer(_ entity: PostConnectTrainerEntity) async throws -> ConnectionInfoEntity {
        let response: PostConnectTrainerResponseDTO = try await networkService.request(
            TraineeTargetType.postConnectTrainer(entity: entity),
            decodingType: PostConnectTrainerResponseDTO.self
        )
        return response.toEntity()
    }
    
    public func postTraineeDietRecord(_ entity: PostTraineeDietRecordEntity, imgData: Data?) async throws {
        let _: EmptyResponse = try await networkService.request(
            TraineeTargetType.postTraineeDietRecord(entity: entity, imgData: imgData),
            decodingType: EmptyResponse.self
        )
        if let namespace: String = cacheNamespace {
            try await sessionCacheClient.clear(namespace: namespace, scope: .trainee) {
                try await cacheStore.clear(namespace: namespace)
            }
        }
    }
    
    public func getActiveDateList(startDate: String, endDate: String) async throws -> [Date] {
        let namespace: String? = cacheNamespace
        let bypassCacheRead: Bool = shouldBypassCacheRead
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if !bypassCacheRead,
           let namespace,
           let cached: [Date] = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadActiveDateList(
                    namespace: namespace,
                    startDate: startDate,
                    endDate: endDate,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("trainee.active_date_list", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric(
            "trainee.active_date_list",
            outcome: bypassCacheRead || namespace == nil ? "bypass" : "fresh_miss"
        )

        do {
            let response: GetActiveDateListResDTO = try await networkService.request(
                TraineeTargetType.getActiveDateList(startDate: startDate, endDate: endDate),
                decodingType: GetActiveDateListResDTO.self
            )
            let dates: [Date] = response.toDates()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveActiveDateList(
                        dates,
                        namespace: namespace,
                        startDate: startDate,
                        endDate: endDate
                    )
                }
            }
            recordCacheMetric("trainee.active_date_list", outcome: "network_refresh")
            return dates
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if !bypassCacheRead,
               let namespace,
               let cached: [Date] = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadActiveDateList(
                        namespace: namespace,
                        startDate: startDate,
                        endDate: endDate,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("trainee.active_date_list", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
    
    public func getActiveDateDetail(date: String) async throws -> TraineeActiveDateDetailEntity {
        let namespace: String? = cacheNamespace
        let bypassCacheRead: Bool = shouldBypassCacheRead
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if !bypassCacheRead,
           let namespace,
           let cached: TraineeActiveDateDetailEntity = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadActiveDateDetail(
                    namespace: namespace,
                    date: date,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("trainee.active_date_detail", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric(
            "trainee.active_date_detail",
            outcome: bypassCacheRead || namespace == nil ? "bypass" : "fresh_miss"
        )

        do {
            let response: GetActiveDateDetailResDTO = try await networkService.request(
                TraineeTargetType.getActiveDateDetail(date: date),
                decodingType: GetActiveDateDetailResDTO.self
            )
            let entity: TraineeActiveDateDetailEntity = response.toEntity()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveActiveDateDetail(
                        entity,
                        namespace: namespace,
                        date: date
                    )
                }
            }
            recordCacheMetric("trainee.active_date_detail", outcome: "network_refresh")
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if !bypassCacheRead,
               let namespace,
               let cached: TraineeActiveDateDetailEntity = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadActiveDateDetail(
                        namespace: namespace,
                        date: date,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("trainee.active_date_detail", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
    
    public func getDietRecordDetail(dietId: Int) async throws -> RecordListItemEntity {
        let namespace: String? = cacheNamespace
        let bypassCacheRead: Bool = shouldBypassCacheRead
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if !bypassCacheRead,
           let namespace,
           let cached: RecordListItemEntity = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadDietRecordDetail(
                    namespace: namespace,
                    dietId: dietId,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("trainee.diet_record_detail", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric(
            "trainee.diet_record_detail",
            outcome: bypassCacheRead || namespace == nil ? "bypass" : "fresh_miss"
        )

        do {
            let response: DietResDTO = try await networkService.request(
                TraineeTargetType.getDietRecordDetail(dietId: dietId),
                decodingType: DietResDTO.self
            )
            let entity: RecordListItemEntity = response.toEntity()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveDietRecordDetail(
                        entity,
                        namespace: namespace,
                        dietId: dietId
                    )
                }
            }
            recordCacheMetric("trainee.diet_record_detail", outcome: "network_refresh")
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if !bypassCacheRead,
               let namespace,
               let cached: RecordListItemEntity = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadDietRecordDetail(
                        namespace: namespace,
                        dietId: dietId,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("trainee.diet_record_detail", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
}

private extension TraineeRepositoryImpl {
    func recordCacheMetric(_ cacheKey: String, outcome: String) {
        cacheMetricsRecorder.record(
            .init(
                repository: "TraineeRepository",
                cacheKey: cacheKey,
                outcome: outcome
            )
        )
    }

    var cacheNamespace: String? {
        MeasurementCacheNamespacePolicy.resolve(
            storedSessionId: try? sessionTokenClient.readSessionId(),
            environment: cachePolicyEnvironment()
        )
    }

    var shouldBypassCacheRead: Bool {
        ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
            environment: cachePolicyEnvironment()
        )
    }
}
