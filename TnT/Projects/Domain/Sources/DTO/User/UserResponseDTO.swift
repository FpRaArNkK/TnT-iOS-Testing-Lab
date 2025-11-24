//
//  UserResponseDTO.swift
//  Domain
//
//  Created by 박민서 on 1/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

/// Trainer, Trainee, Unregistered로 구분되는 MemberTypeDTO
public enum MemberTypeResDTO: String, Decodable {
    case trainer = "TRAINER"
    case trainee = "TRAINEE"
    case unregistered = "UNREGISTERED"
    case unknown = ""
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        self = MemberTypeResDTO(rawValue: rawValue) ?? .unknown
    }
}

public enum MemberType: String, Decodable {
    case trainer = "TRAINER"
    case trainee = "TRAINEE"
    case unregistered = "UNREGISTERED"
    
    public init?(rawValue: String) {
        switch rawValue.lowercased() {
        case "TRAINER":
            self = .trainer
        case "TRAINEE":
            self = .trainee
        case "UNREGISTERED":
            self = .unregistered
        default:
            return nil
        }
    }
}
    
/// 로그아웃 응답 DTO
public struct PostLogoutResDTO: Decodable {
    let sessionId: String
}

/// 회원탈퇴 응답 DTO
public typealias PostWithdrawalResDTO = EmptyResponse
