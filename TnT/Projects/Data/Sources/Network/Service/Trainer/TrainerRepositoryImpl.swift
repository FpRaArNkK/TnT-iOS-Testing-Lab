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
    private let cacheFreshTimeInterval: TimeInterval
    private let cacheStaleFallbackTimeInterval: TimeInterval
    
    public init() {
        self.init(
            networkService: NetworkService.shared,
            cacheStore: TrainerDomainCacheStore.live,
            sessionTokenClient: .live
        )
    }

    init(
        networkService: any NetworkServing,
        cacheStore: any TrainerDomainCacheStoring = TrainerDomainCacheStore.live,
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

        if let namespace,
           let cached: GetDateSessionListEntity = try? await cacheStore.loadDateSessionList(
            namespace: namespace,
            date: date,
            maxAge: cacheFreshTimeInterval
        ) {
            return cached
        }

        do {
            let response: GetDateSessionListDTO = try await networkService.request(
                TrainerTargetType.getDateLessonList(date: date),
                decodingType: GetDateSessionListDTO.self
            )
            let entity: GetDateSessionListEntity = response.toEntity()
            if let namespace {
                try? await cacheStore.saveDateSessionList(
                    entity,
                    namespace: namespace,
                    date: date
                )
            }
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: GetDateSessionListEntity = try? await cacheStore.loadDateSessionList(
                namespace: namespace,
                date: date,
                maxAge: cacheStaleFallbackTimeInterval
            ) {
                return cached
            }
            throw error
        }
    }
    
    public func getMonthlyLessonList(year: Int, month: Int) async throws -> [DailyLessonCountEntity] {
        let namespace: String? = cacheNamespace

        if let namespace,
           let cached: [DailyLessonCountEntity] = try? await cacheStore.loadMonthlyLessonList(
            namespace: namespace,
            year: year,
            month: month,
            maxAge: cacheFreshTimeInterval
        ) {
            return cached
        }

        do {
            let response: GetMonthlyLessonListResDTO = try await networkService.request(
                TrainerTargetType.getMonthlyLessonList(year: year, month: month),
                decodingType: GetMonthlyLessonListResDTO.self
            )
            let entity: [DailyLessonCountEntity] = response.toEntity()
            if let namespace {
                try? await cacheStore.saveMonthlyLessonList(
                    entity,
                    namespace: namespace,
                    year: year,
                    month: month
                )
            }
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: [DailyLessonCountEntity] = try? await cacheStore.loadMonthlyLessonList(
                namespace: namespace,
                year: year,
                month: month,
                maxAge: cacheStaleFallbackTimeInterval
            ) {
                return cached
            }
            throw error
        }
    }
    
    public func getConnectedTraineeInfo(trainerId: Int64, traineeId: Int64) async throws -> ConnectedTraineeInfoEntity {
        let namespace: String? = cacheNamespace

        if let namespace,
           let cached: ConnectedTraineeInfoEntity = try? await cacheStore.loadConnectedTraineeInfo(
            namespace: namespace,
            trainerId: trainerId,
            traineeId: traineeId,
            maxAge: cacheFreshTimeInterval
        ) {
            return cached
        }

        do {
            let response: GetConnectedTraineeInfoResponseDTO = try await networkService.request(
                TrainerTargetType.getConnectedTraineeInfo(trainerId: trainerId, traineeId: traineeId),
                decodingType: GetConnectedTraineeInfoResponseDTO.self
            )
            let entity: ConnectedTraineeInfoEntity = response.toEntity()
            if let namespace {
                try? await cacheStore.saveConnectedTraineeInfo(
                    entity,
                    namespace: namespace,
                    trainerId: trainerId,
                    traineeId: traineeId
                )
            }
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: ConnectedTraineeInfoEntity = try? await cacheStore.loadConnectedTraineeInfo(
                namespace: namespace,
                trainerId: trainerId,
                traineeId: traineeId,
                maxAge: cacheStaleFallbackTimeInterval
            ) {
                return cached
            }
            throw error
        }
    }
    
    public func getActiveTraineesList() async throws -> GetActiveTraineesListResEntity {
        let namespace: String? = cacheNamespace

        if let namespace,
           let cached: GetActiveTraineesListResEntity = try? await cacheStore.loadActiveTraineesList(
            namespace: namespace,
            maxAge: cacheFreshTimeInterval
        ) {
            return cached
        }

        do {
            let response: GetActiveTraineesListResDTO = try await networkService.request(
                TrainerTargetType.getActiveTraineesList,
                decodingType: GetActiveTraineesListResDTO.self
            )
            let entity: GetActiveTraineesListResEntity = response.toEntity()
            if let namespace {
                try? await cacheStore.saveActiveTraineesList(entity, namespace: namespace)
            }
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if let namespace,
               let cached: GetActiveTraineesListResEntity = try? await cacheStore.loadActiveTraineesList(
                namespace: namespace,
                maxAge: cacheStaleFallbackTimeInterval
            ) {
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
            try await cacheStore.clear(namespace: namespace)
        }
    }
    
    public func putCompleteLesson(lessonId: Int) async throws {
        let _: EmptyResponse = try await networkService.request(
            TrainerTargetType.putCompleteLesson(lessonId: lessonId),
            decodingType: EmptyResponse.self
        )
        if let namespace: String = cacheNamespace {
            try await cacheStore.clear(namespace: namespace)
        }
    }
}

private extension TrainerRepositoryImpl {
    var cacheNamespace: String? {
        guard let sessionId: String = try? sessionTokenClient.readSessionId(),
              !sessionId.isEmpty else {
            return nil
        }
        return sessionId
    }
}
