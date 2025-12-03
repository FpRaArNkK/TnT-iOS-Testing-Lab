//
//  UserTargetType.swift
//  Data
//
//  Created by 박민서 on 1/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import UIKit

import Domain

/// 사용자 관련 API 요청 타입 정의
public enum UserTargetType {
    /// 로그인 세션 유효 확인
    case getSessionCheck
    /// 소셜 로그인 요청
    case postSocialLogin(entity: PostSocialEntity)
    /// 회원가입 요청
    case postSignUp(entity: PostSignUpEntity)
    /// 로그아웃 요청
    case postLogout
    /// 회원 탈퇴 요청
    case postWithdrawal
    /// 마이페이지 정보 요청
    case getMyPageInfo
    /// 회원 정보 수정 요청
    case putMyInfo(entity: EditUserInfoEntity)
}

extension UserTargetType: TargetType {
    var baseURL: URL {
        return URL(string: Config.apiBaseUrlDev)!
    }
    
    var path: String {
        switch self {
        case .getSessionCheck:
            return "/check-session"
            
        case .postSocialLogin:
            return "/login"
            
        case .postSignUp:
            return "/members/sign-up"
            
        case .postLogout:
            return "/logout"
            
        case .postWithdrawal:
            return "/members/withdraw"
            
        case .getMyPageInfo, .putMyInfo:
            return "/members"
        }
    }
    
    var method: HTTPMethod {
        switch self {
        case .getSessionCheck, .getMyPageInfo:
            return .get
            
        case .postSocialLogin, .postSignUp, .postLogout, .postWithdrawal:
            return .post
        
        case .putMyInfo:
            return .put
        }
    }
    
    var task: RequestTask {
        switch self {
        case .getSessionCheck, .postLogout, .postWithdrawal, .getMyPageInfo:
            return .requestPlain
        
        case .postSocialLogin(let entity):
            return .requestJSONEncodable(encodable: entity.toRequestPayload())
            
        case let .postSignUp(entity):
            guard let payload: PostSignUpRequestPayload = entity.toRequestPayload() else {
                return .requestPlain
            }
            return makeProfileMultipartUpload(dto: payload, imageData: entity.imageData)
            
        case let .putMyInfo(entity):
            return makeProfileMultipartUpload(dto: entity.toRequestPayload(), imageData: entity.profileImage)
        }
    }
    
    var headers: [String: String]? {
        switch self {
        case .getSessionCheck, .postLogout, .postWithdrawal, .getMyPageInfo:
            return nil
            
        case .postSocialLogin:
            return ["Content-Type": "application/json"]
            
        case .postSignUp:
            return [
                "Content-Type": "multipart/form-data",
                "Authorization": "SESSION-ID 1111"
            ]
            
        case .putMyInfo:
            return ["Content-Type": "multipart/form-data"]
        }
    }
    
    var interceptors: [any Interceptor] {
        switch self {
        case .getSessionCheck, .postLogout, .postWithdrawal, .getMyPageInfo, .putMyInfo:
            return [
                LoggingInterceptor(),
                AuthTokenInterceptor(),
                ProgressIndicatorInterceptor(),
                ResponseValidatorInterceptor(),
                RetryInterceptor(maxRetryCount: 2)
            ]
        default:
            return [
                LoggingInterceptor(),
                ResponseValidatorInterceptor(),
                ProgressIndicatorInterceptor(),
                RetryInterceptor(maxRetryCount: 2)
            ]
        }
    }

    var unauthorizedFeedbackPolicy: UnauthorizedFeedbackPolicy {
        switch self {
        case .getSessionCheck:
            return .suppressGlobalSessionExpired
        default:
            return .showGlobalSessionExpired
        }
    }
    
    /// 프로필 멀티파트 업로드 (DTO + 선택 이미지)
    private func makeProfileMultipartUpload<T: Encodable>(dto: T, imageData: Data?) -> RequestTask {
        let jsons: [MultipartJSON] = [.init(jsonName: "request", json: dto)]
        var files: [MultipartFile] = []

        if let imageData {
            let format = imageData.imageFormat
            let fileInfo = (
                name: "profile.\(format.fileExtension)",
                mime: format.mimeType
            )
            
            let compressedData: Data
            if let image = UIImage(data: imageData),
               let data = image.compressedData(maxSizeMB: 10.0, isPNG: format == .png) {
                compressedData = data
            } else {
                compressedData = imageData
            }

            files = [
                .init(
                    fieldName: "profileImage",
                    fileName: fileInfo.name,
                    mimeType: fileInfo.mime,
                    data: compressedData
                )
            ]
        }

        return .uploadMultipart(jsons: jsons, files: files, additionalFields: [:])
    }
}
