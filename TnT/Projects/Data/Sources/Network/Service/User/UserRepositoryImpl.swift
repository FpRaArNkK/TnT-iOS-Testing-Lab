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
    
    public init() {
        self.networkService = NetworkService.shared
    }

    init(networkService: any NetworkServing) {
        self.networkService = networkService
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
    
    /// 마이페이지 요청을 수행
    public func getMyPageInfo() async throws -> UserMyPageEntity {
        let response: GetMyPageInfoResDTO = try await networkService.request(
            UserTargetType.getMyPageInfo,
            decodingType: GetMyPageInfoResDTO.self
        )
        return response.toEntity()
    }
    
    ///  내 정보 수정 요청을 수행
    public func putMyInfo(_ entity: EditUserInfoEntity) async throws {
        let _: EmptyResponse = try await networkService.request(
            UserTargetType.putMyInfo(entity: entity),
            decodingType: EmptyResponse.self
        )
    }
}
