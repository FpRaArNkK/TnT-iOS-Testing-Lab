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
    private let cacheFreshTimeInterval: TimeInterval
    private let cacheStaleFallbackTimeInterval: TimeInterval
    
    public init() {
        self.init(
            networkService: NetworkService.shared,
            cacheStore: TraineeDomainCacheStore.live,
            sessionTokenClient: .live
        )
    }

    init(
        networkService: any NetworkServing,
        cacheStore: any TraineeDomainCacheStoring = TraineeDomainCacheStore.live,
        sessionTokenClient: SessionTokenClient = .live,
        cacheFreshTimeInterval: TimeInterval = 60 * 5,
        cacheStaleFallbackTimeInterval: TimeInterval = 60 * 60 * 24
    ) {
        self.networkService = networkService
        self.cacheStore = cacheStore
        self.sessionTokenClient = sessionTokenClient
        self.cacheFreshTimeInterval = cacheFreshTimeInterval
        self.cacheStaleFallbackTimeInterval = cacheStaleFallbackTimeInterval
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
            try await cacheStore.clear(namespace: namespace)
        }
    }
    
    public func getActiveDateList(startDate: String, endDate: String) async throws -> [Date] {
        let namespace: String? = cacheNamespace

        if let namespace,
           let cached: [Date] = try? await cacheStore.loadActiveDateList(
            namespace: namespace,
            startDate: startDate,
            endDate: endDate,
            maxAge: cacheFreshTimeInterval
        ) {
            return cached
        }

        do {
            let response: GetActiveDateListResDTO = try await networkService.request(
                TraineeTargetType.getActiveDateList(startDate: startDate, endDate: endDate),
                decodingType: GetActiveDateListResDTO.self
            )
            let dates: [Date] = response.toDates()
            if let namespace {
                try? await cacheStore.saveActiveDateList(
                    dates,
                    namespace: namespace,
                    startDate: startDate,
                    endDate: endDate
                )
            }
            return dates
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: [Date] = try? await cacheStore.loadActiveDateList(
                namespace: namespace,
                startDate: startDate,
                endDate: endDate,
                maxAge: cacheStaleFallbackTimeInterval
            ) {
                return cached
            }
            throw error
        }
    }
    
    public func getActiveDateDetail(date: String) async throws -> TraineeActiveDateDetailEntity {
        let namespace: String? = cacheNamespace

        if let namespace,
           let cached: TraineeActiveDateDetailEntity = try? await cacheStore.loadActiveDateDetail(
            namespace: namespace,
            date: date,
            maxAge: cacheFreshTimeInterval
        ) {
            return cached
        }

        do {
            let response: GetActiveDateDetailResDTO = try await networkService.request(
                TraineeTargetType.getActiveDateDetail(date: date),
                decodingType: GetActiveDateDetailResDTO.self
            )
            let entity: TraineeActiveDateDetailEntity = response.toEntity()
            if let namespace {
                try? await cacheStore.saveActiveDateDetail(
                    entity,
                    namespace: namespace,
                    date: date
                )
            }
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: TraineeActiveDateDetailEntity = try? await cacheStore.loadActiveDateDetail(
                namespace: namespace,
                date: date,
                maxAge: cacheStaleFallbackTimeInterval
            ) {
                return cached
            }
            throw error
        }
    }
    
    public func getDietRecordDetail(dietId: Int) async throws -> RecordListItemEntity {
        let namespace: String? = cacheNamespace

        if let namespace,
           let cached: RecordListItemEntity = try? await cacheStore.loadDietRecordDetail(
            namespace: namespace,
            dietId: dietId,
            maxAge: cacheFreshTimeInterval
        ) {
            return cached
        }

        do {
            let response: DietResDTO = try await networkService.request(
                TraineeTargetType.getDietRecordDetail(dietId: dietId),
                decodingType: DietResDTO.self
            )
            let entity: RecordListItemEntity = response.toEntity()
            if let namespace {
                try? await cacheStore.saveDietRecordDetail(
                    entity,
                    namespace: namespace,
                    dietId: dietId
                )
            }
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: RecordListItemEntity = try? await cacheStore.loadDietRecordDetail(
                namespace: namespace,
                dietId: dietId,
                maxAge: cacheStaleFallbackTimeInterval
            ) {
                return cached
            }
            throw error
        }
    }
}

private extension TraineeRepositoryImpl {
    var cacheNamespace: String? {
        guard let sessionId: String = try? sessionTokenClient.readSessionId(),
              !sessionId.isEmpty else {
            return nil
        }
        return sessionId
    }
}
