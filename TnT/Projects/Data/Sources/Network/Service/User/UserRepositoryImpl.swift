//
//  UserRepositoryImpl.swift
//  Data
//
//  Created by 박민서 on 1/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import Dependencies

import Domain

/// 사용자 관련 네트워크 요청을 처리하는 UserRepository 구현체
public struct UserRepositoryImpl: UserRepository {
    private let networkService: any NetworkServing
    private let cacheStore: any UserDomainCacheStoring
    private let sessionTokenClient: SessionTokenClient
    private let cacheMetricsRecorder: RepositoryCacheMetricsRecorder
    private let sessionCacheClient: SessionDomainCacheClient
    private let cacheFreshTimeInterval: TimeInterval
    private let cacheStaleFallbackTimeInterval: TimeInterval
    private let cachePolicyEnvironment: @Sendable () -> [String: String]
    
    public init() {
        self.init(
            networkService: NetworkService.shared,
            cacheStore: UserDomainCacheStore.live,
            sessionTokenClient: .live,
            cacheMetricsRecorder: .performanceIfEnabled,
            sessionCacheClient: .live
        )
    }

    init(
        networkService: any NetworkServing,
        cacheStore: any UserDomainCacheStoring = UserDomainCacheStore.live,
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
    
    /// 로그인 세션 유효 체크 요청을 수행
    public func getSessionCheck() async throws -> SessionCheckEntity {
        let response: GetSessionCheckResDTO = try await networkService.request(
            UserTargetType.getSessionCheck,
            decodingType: GetSessionCheckResDTO.self
        )
        return response.toEntity()
    }

    public func getSessionCheckOutcome() async -> SessionCheckOutcome {
        do {
            let sessionCheck: SessionCheckEntity = try await getSessionCheck()
            return .success(sessionCheck)
        } catch let error as NetworkError {
            switch error {
            case .unauthorized:
                return .invalidSession
            default:
                return .transportFailure
            }
        } catch {
            return .transportFailure
        }
    }

    public func performSessionCacheMaintenance() async throws {
        try await sessionCacheClient.performMaintenance()
    }
    
    /// 소셜 로그인 요청을 수행
    public func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity {
        let response: PostSocialLoginResDTO = try await networkService.request(
            UserTargetType.postSocialLogin(entity: entity),
            decodingType: PostSocialLoginResDTO.self
        )
        return response.toEntity()
    }
    
    /// 회원가입 요청을 수행
    public func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity {
        let response: PostSignUpResDTO = try await networkService.request(
            UserTargetType.postSignUp(entity: entity),
            decodingType: PostSignUpResDTO.self
        )
        return response.toEntity()
    }
    
    /// 로그아웃 요청을 수행
    public func postLogout() async throws {
        let _: EmptyResponse = try await networkService.request(
            UserTargetType.postLogout,
            decodingType: EmptyResponse.self
        )
    }
    
    /// 회원탈퇴 요청을 수행
    public func postWithdrawal() async throws {
        let _: EmptyResponse = try await networkService.request(
            UserTargetType.postWithdrawal,
            decodingType: EmptyResponse.self
        )
    }

    /// 현재 세션에 속한 모든 도메인 캐시를 정리합니다.
    public func clearSessionCaches() async throws {
        guard let namespace: String = try resolveCacheNamespace() else { return }
        try await sessionCacheClient.clear(namespace: namespace)
    }
    
    /// 마이페이지 요청을 수행
    public func getMyPageInfo() async throws -> UserMyPageEntity {
        let namespace: String? = cacheNamespace
        let bypassCacheRead: Bool = shouldBypassCacheRead
        let writePermit: SessionCacheWritePermit? = await sessionCacheClient.makeWritePermit(namespace: namespace)

        if !bypassCacheRead,
           let namespace,
           let cached: UserMyPageEntity = try? await sessionCacheClient.loadIfAccessible(
            namespace: namespace,
            operation: {
                try await cacheStore.loadMyPageInfo(
                    namespace: namespace,
                    maxAge: cacheFreshTimeInterval
                )
            }
           ) {
            recordCacheMetric("user.my_page_info", outcome: "fresh_hit")
            return cached
        }

        recordCacheMetric(
            "user.my_page_info",
            outcome: bypassCacheRead || namespace == nil ? "bypass" : "fresh_miss"
        )

        do {
            let response: GetMyPageInfoResDTO = try await networkService.request(
                UserTargetType.getMyPageInfo,
                decodingType: GetMyPageInfoResDTO.self
            )
            let entity: UserMyPageEntity = response.toEntity()
            if let namespace,
               let writePermit {
                _ = try? await sessionCacheClient.withWritePermit(writePermit) {
                    try await cacheStore.saveMyPageInfo(entity, namespace: namespace)
                }
            }
            recordCacheMetric("user.my_page_info", outcome: "network_refresh")
            return entity
        } catch {
            guard error.allowsRepositoryStaleFallback else { throw error }

            if !bypassCacheRead,
               let namespace,
               let cached: UserMyPageEntity = try? await sessionCacheClient.loadIfAccessible(
                namespace: namespace,
                operation: {
                    try await cacheStore.loadMyPageInfo(
                        namespace: namespace,
                        maxAge: cacheStaleFallbackTimeInterval
                    )
                }
               ) {
                recordCacheMetric("user.my_page_info", outcome: "stale_fallback")
                return cached
            }
            throw error
        }
    }
    
    ///  내 정보 수정 요청을 수행
    public func putMyInfo(_ entity: EditUserInfoEntity) async throws {
        let _: EmptyResponse = try await networkService.request(
            UserTargetType.putMyInfo(entity: entity),
            decodingType: EmptyResponse.self
        )
        if let namespace: String = cacheNamespace {
            try await sessionCacheClient.clear(namespace: namespace, scope: .user) {
                try await cacheStore.clear(namespace: namespace)
            }
        }
    }
}

private extension UserRepositoryImpl {
    func recordCacheMetric(_ cacheKey: String, outcome: String) {
        cacheMetricsRecorder.record(
            .init(
                repository: "UserRepository",
                cacheKey: cacheKey,
                outcome: outcome
            )
        )
    }

    var cacheNamespace: String? {
        try? resolveCacheNamespace()
    }

    func resolveCacheNamespace() throws -> String? {
        MeasurementCacheNamespacePolicy.resolve(
            storedSessionId: try sessionTokenClient.readSessionId(),
            environment: cachePolicyEnvironment()
        )
    }

    var shouldBypassCacheRead: Bool {
        ScreenCacheMeasurementPolicy.shouldBypassCacheRead(
            environment: cachePolicyEnvironment()
        )
    }
}
