//
//  TraineeUseCase.swift
//  Domain
//
//  Created by 박민서 on 1/26/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

// MARK: - TraineeUseCase 프로토콜
public protocol TraineeUseCase {
    /// 입력 초대 코드 검증
    func validateInvitationCode(_ code: String) -> Bool
    /// 초대 코드 입력 상태를 한 번에 계산
    func validateInvitationCodeInput(_ code: String) -> InvitationCodeValidationResult
    /// 입력 PT 시작일 검증
    func validateStartDate(_ startDate: String) -> Bool
    /// PT 횟수 검증
    func validatePtCount(_ count: String) -> Bool
    /// 트레이니 수업 정보 입력 상태를 한 번에 계산
    func validateTrainingInfo(
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> TrainingInfoValidationResult
    /// 트레이너 연결 요청을 Presentation 입력값 기준으로 정규화
    func makeConnectTrainerRequest(
        invitationCode: String,
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> PostConnectTrainerReqDTO?
    
    // MARK: API Call
    /// API Call - 트레이너 초대 코드 인증 API 호출
    func verifyTrainerInvitationCode(_ code: String) async throws -> InvitationCodeVerificationResult
    /// API Call - 트레이니 - 트레이너 연결 API 호출
    func connectTrainer(_ reqDTO: PostConnectTrainerReqDTO) async throws -> ConnectionInfoEntity
}

// MARK: - Default 구현체
public struct DefaultTraineeUseCase: TraineeUseCase {
    private let trainerRepository: TrainerRepository
    private let traineeRepository: TraineeRepository
    
    public init(trainerRepository: TrainerRepository, traineeRepository: TraineeRepository) {
        self.trainerRepository = trainerRepository
        self.traineeRepository = traineeRepository
    }
    
    public func validateInvitationCode(_ code: String) -> Bool {
        return !code.isEmpty && TraineePolicy.invitationInput.textValidation(code)
    }

    public func validateInvitationCodeInput(_ code: String) -> InvitationCodeValidationResult {
        guard !code.isEmpty else {
            return InvitationCodeValidationResult(
                invitationCodeState: .empty,
                isVerifyButtonEnabled: false,
                isNextButtonEnabled: false
            )
        }

        guard validateInvitationCode(code) else {
            return InvitationCodeValidationResult(
                invitationCodeState: .invalid,
                isVerifyButtonEnabled: false,
                isNextButtonEnabled: false
            )
        }

        return InvitationCodeValidationResult(
            invitationCodeState: .valid,
            isVerifyButtonEnabled: true,
            isNextButtonEnabled: false
        )
    }
    
    public func validateStartDate(_ startDate: String) -> Bool {
        return !startDate.isEmpty && TraineePolicy.startDateInput.textValidation(startDate)
    }
    
    public func validatePtCount(_ count: String) -> Bool {
        return !count.isEmpty && TraineePolicy.ptCountInput.textValidation(count)
    }

    public func validateTrainingInfo(
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> TrainingInfoValidationResult {
        let startDateState: InputFieldState = {
            guard !startDate.isEmpty else { return .empty }
            return validateStartDate(startDate) ? .valid : .invalid
        }()

        let currentCountState: InputFieldState = {
            guard !currentCount.isEmpty else { return .empty }
            return validatePtCount(currentCount) ? .valid : .invalid
        }()

        let totalCountState: InputFieldState = {
            guard !totalCount.isEmpty else { return .empty }
            return validatePtCount(totalCount) ? .valid : .invalid
        }()

        if let current = Int(currentCount),
           let total = Int(totalCount),
           current > total {
            return TrainingInfoValidationResult(
                startDateState: startDateState,
                currentCountState: .invalid,
                totalCountState: .invalid,
                isNextButtonEnabled: false
            )
        }

        let startDateValid: Bool = !startDate.isEmpty && startDateState == .valid
        let currentCountValid: Bool = !currentCount.isEmpty && currentCountState == .valid
        let totalCountValid: Bool = !totalCount.isEmpty && totalCountState == .valid

        return TrainingInfoValidationResult(
            startDateState: startDateState,
            currentCountState: currentCountState,
            totalCountState: totalCountState,
            isNextButtonEnabled: startDateValid && currentCountValid && totalCountValid
        )
    }

    public func makeConnectTrainerRequest(
        invitationCode: String,
        startDate: String,
        currentCount: String,
        totalCount: String
    ) -> PostConnectTrainerReqDTO? {
        guard let finishedPtCount = Int(currentCount),
              let totalPtCount = Int(totalCount) else {
            return nil
        }

        return PostConnectTrainerReqDTO(
            invitationCode: invitationCode,
            startDate: startDate.replacingOccurrences(of: "/", with: "-"),
            totalPtCount: totalPtCount,
            finishedPtCount: finishedPtCount
        )
    }
    
    // MARK: API Call
    public func verifyTrainerInvitationCode(_ code: String) async throws -> InvitationCodeVerificationResult {
        let result: GetVerifyInvitationCodeResDTO = try await trainerRepository.getVerifyInvitationCode(code: code)
        let trainerName: String? = result.isVerified ? result.trainerName : nil
        let isVerified: Bool = result.isVerified && trainerName != nil
        return InvitationCodeVerificationResult(
            invitationCodeState: isVerified ? .valid : .invalid,
            trainerName: isVerified ? trainerName : nil,
            isNextButtonEnabled: isVerified
        )
    }
    
    public func connectTrainer(_ reqDTO: PostConnectTrainerReqDTO) async throws -> ConnectionInfoEntity {
        let resDTO: PostConnectTrainerResDTO = try await traineeRepository.postConnectTrainer(reqDTO)
        return ConnectionInfoEntity(
            trainerName: resDTO.trainerName,
            traineeName: resDTO.traineeName,
            trainerProfileImageUrl: resDTO.trainerProfileImageUrl,
            traineeProfileImageUrl: resDTO.traineeProfileImageUrl
        )
    }
}

// MARK: Repository
extension DefaultTraineeUseCase: TraineeRepository {
    public func postConnectTrainer(_ reqDTO: PostConnectTrainerReqDTO) async throws -> PostConnectTrainerResDTO {
        return try await traineeRepository.postConnectTrainer(reqDTO)
    }
    
    public func postTraineeDietRecord(_ reqDTO: PostTraineeDietRecordReqDTO, imgData: Data?) async throws -> PostTraineeDietRecordResDTO {
        return try await traineeRepository.postTraineeDietRecord(reqDTO, imgData: imgData)
    }
    
    public func getActiveDateList(startDate: String, endDate: String) async throws -> GetActiveDateListResDTO {
        return try await traineeRepository.getActiveDateList(startDate: startDate, endDate: endDate)
    }
    
    public func getActiveDateDetail(date: String) async throws -> GetActiveDateDetailResDTO {
        return try await traineeRepository.getActiveDateDetail(date: date)
    }
    
    public func getDietRecordDetail(dietId: Int) async throws -> GetDietRecordDetailResDTO {
        return try await traineeRepository.getDietRecordDetail(dietId: dietId)
    }
}
