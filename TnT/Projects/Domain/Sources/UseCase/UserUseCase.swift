//
//  UserUseCase.swift
//  Domain
//
//  Created by 박민서 on 1/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Dependencies
import Foundation

// MARK: - UserUseCase 프로토콜
public protocol UserUseCase {
    /// 개별 필드 - 사용자 이름 검증
    func validateUserName(_ name: String) -> Bool
    /// 사용자 이름 입력 상태를 한 번에 계산
    func validateUserNameInput(_ name: String) -> TextInputValidationResult
    /// 개별 필드 - 생년월일 검증
    func validateBirthDate(_ birthDate: String) -> Bool
    /// 개별 필드 - 키 검증
    func validateHeight(_ height: String) -> Bool
    /// 개별 필드 - 몸무게 검증
    func validateWeight(_ weight: String) -> Bool
    /// 개별 필드 - 주의사항 검증
    func validatePrecaution(_ text: String) -> Bool
    /// 주의사항 입력 상태를 한 번에 계산
    func validatePrecautionInput(_ text: String) -> TextInputValidationResult
    /// 이름 최대 길이 제한
    func getMaxNameLength() -> Int
    /// 주의사항 최대 길이 제한
    func getPrecautionMaxLength() -> Int
    /// 트레이니 기본 정보 입력 상태를 한 번에 계산
    func validateBasicInfo(
        birthDate: String,
        height: String,
        weight: String
    ) -> BasicInfoValidationResult

    // MARK: API Call
    func getSessionCheck() async throws -> SessionCheckEntity
    func getSessionCheckOutcome() async -> SessionCheckOutcome
    func performSessionCacheMaintenance() async throws
    func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity
    func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity
    func postLogout() async throws
    func postWithdrawal() async throws
    func clearSessionCaches() async throws
    func getMyPageInfo() async throws -> UserMyPageEntity
    func putMyInfo(_ entity: EditUserInfoEntity) async throws
}

// MARK: - Default 구현체
public struct DefaultUserUseCase: UserUseCase {
    
    public let userRepostiory: UserRepository
    
    public init(userRepostiory: UserRepository) {
        self.userRepostiory = userRepostiory
    }
    
    // MARK: - Usecase
    public func validateUserName(_ name: String) -> Bool {
        return !name.isEmpty && UserPolicy.userNameInput.textValidation(name)
    }

    public func validateUserNameInput(_ name: String) -> TextInputValidationResult {
        let isValid: Bool = validateUserName(name)
        return TextInputValidationResult(
            fieldState: name.isEmpty ? .empty : (isValid ? .valid : .invalid),
            isActionEnabled: isValid
        )
    }
    
    public func validateBirthDate(_ birthDate: String) -> Bool {
        return birthDate.isEmpty || UserPolicy.birthDateInput.textValidation(birthDate)
    }
    
    public func validateHeight(_ height: String) -> Bool {
        return !height.isEmpty && UserPolicy.heightInput.textValidation(height)
    }
    
    public func validateWeight(_ weight: String) -> Bool {
        return !weight.isEmpty && UserPolicy.weightInput.textValidation(weight)
    }
    
    public func validatePrecaution(_ text: String) -> Bool {
        return UserPolicy.precautionInput.textValidation(text)
    }

    public func validatePrecautionInput(_ text: String) -> TextInputValidationResult {
        let isValid: Bool = !text.isEmpty && validatePrecaution(text)
        return TextInputValidationResult(
            fieldState: text.isEmpty ? .empty : (isValid ? .valid : .invalid),
            isActionEnabled: isValid
        )
    }
    
    public func getMaxNameLength() -> Int {
        return UserPolicy.maxNameLength
    }
    
    public func getPrecautionMaxLength() -> Int {
        return UserPolicy.maxPrecautionLength
    }

    public func validateBasicInfo(
        birthDate: String,
        height: String,
        weight: String
    ) -> BasicInfoValidationResult {
        let birthDateState: InputFieldState = {
            guard !birthDate.isEmpty else { return .empty }
            return validateBirthDate(birthDate) ? .valid : .invalid
        }()

        let heightState: InputFieldState = {
            guard !height.isEmpty else { return .empty }
            return validateHeight(height) ? .valid : .invalid
        }()

        let weightState: InputFieldState = {
            guard !weight.isEmpty else { return .empty }
            return validateWeight(weight) ? .valid : .invalid
        }()

        let birthDateValid: Bool = birthDate.isEmpty || birthDateState == .valid
        let heightValid: Bool = height.isEmpty || heightState == .valid
        let weightValid: Bool = weight.isEmpty || weightState == .valid

        return BasicInfoValidationResult(
            birthDateState: birthDateState,
            heightState: heightState,
            weightState: weightState,
            isNextButtonEnabled: birthDateValid && heightValid && weightValid
        )
    }
}

// MARK: - Repository
extension DefaultUserUseCase: UserRepository {
    public func getSessionCheck() async throws -> SessionCheckEntity {
        return try await userRepostiory.getSessionCheck()
    }

    public func getSessionCheckOutcome() async -> SessionCheckOutcome {
        return await userRepostiory.getSessionCheckOutcome()
    }

    public func performSessionCacheMaintenance() async throws {
        try await userRepostiory.performSessionCacheMaintenance()
    }
    
    public func postSocialLogin(_ entity: PostSocialEntity) async throws -> PostSocialLoginResEntity {
        return try await userRepostiory.postSocialLogin(entity)
    }

    public func postSignUp(_ entity: PostSignUpEntity) async throws -> PostSignUpResEntity {
        return try await userRepostiory.postSignUp(entity)
    }
    
    public func postLogout() async throws {
        try await userRepostiory.postLogout()
    }
    
    public func postWithdrawal() async throws {
        try await userRepostiory.postWithdrawal()
    }

    public func clearSessionCaches() async throws {
        try await userRepostiory.clearSessionCaches()
    }
    
    public func getMyPageInfo() async throws -> UserMyPageEntity {
        return try await userRepostiory.getMyPageInfo()
    }
    
    public func putMyInfo(_ entity: EditUserInfoEntity) async throws {
        try await userRepostiory.putMyInfo(entity)
    }
}
