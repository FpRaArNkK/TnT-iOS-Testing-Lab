//
//  UserRepository.swift
//  Domain
//
//  Created by 박민서 on 1/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

/// 사용자 관련 데이터를 관리하는 UserRepository 프로토콜
/// - 실제 네트워크 요청은 이 인터페이스를 구현한 `UserRepositoryImpl`에서 수행됩니다.
public protocol UserRepository {
    /// 로그인 세션 유효 확인
    /// - Returns: 세션 유효 시, 멤버 타입 정보를 포함한 entity
    /// - Throws: 네트워크 오류 또는 서버에서 반환한 오류를 발생시킬 수 있음
    func getSessionCheck() async throws -> SessionCheckEntity

    /// 앱 bootstrap에서 바로 사용할 수 있는 세션 확인 결과
    func getSessionCheckOutcome() async -> SessionCheckOutcome

    /// 저장된 세션 유무와 관계없이 실행하는 세션 캐시 유지보수
    func performSessionCacheMaintenance() async throws
    
    /// 소셜 로그인 요청
    /// - Parameter entity: 소셜 로그인 요청에 필요한 데이터
    /// - Returns: 로그인 성공 시, 사용자 정보를 포함한 응답 entity
    /// - Throws: 네트워크 오류 또는 서버에서 반환한 오류를 발생시킬 수 있음
    func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity
    
    /// 회원가입 요청
    /// - Parameters:
    ///   - entity: 회원가입 요청에 필요한 데이터
    /// - Returns: 회원가입 성공 시, 사용자 정보를 포함한 응답 entity
    /// - Throws: 네트워크 오류 또는 서버에서 반환한 오류를 발생시킬 수 있음
    func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity
    
    /// 로그아웃 요청
    /// - Throws: 네트워크 오류 또는 서버에서 반환한 오류를 발생시킬 수 있음
    func postLogout() async throws
    
    /// 회원탈퇴 요청
    /// - Throws: 네트워크 오류 또는 서버에서 반환한 오류를 발생시킬 수 있음
    func postWithdrawal() async throws

    /// 현재 세션에 속한 도메인 캐시 정리
    /// - Throws: 캐시 저장소 정리 중 발생한 오류
    func clearSessionCaches() async throws
    
    /// 마이페이지 정보 요청
    /// - Returns: 마이페이지 표시에 필요한 응답 entity
    /// - Throws: 네트워크 오류 또는 서버에서 반환한 오류를 발생시킬 수 있음
    func getMyPageInfo() async throws -> UserMyPageEntity
    
    /// 마이페이지 정보 수정 요청
    /// - Throws: 네트워크 오류 또는 서버에서 반환한 오류를 발생시킬 수 있음
    func putMyInfo(_ entity: EditUserInfoEntity) async throws
}
