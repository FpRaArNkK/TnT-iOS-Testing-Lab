//
//  TraineeActiveDateDetailResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

import Domain

struct GetActiveDateDetailResDTO: Decodable {
    let date: String
    let ptInfo: PTInfoResDTO?
    let diets: [DietResDTO]

    enum CodingKeys: String, CodingKey {
        case date
        case ptInfo
        case diets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(String.self, forKey: .date)
        diets = try container.decode([DietResDTO].self, forKey: .diets)

        let decodedPTInfo: PTInfoResDTO? = try container.decodeIfPresent(PTInfoResDTO.self, forKey: .ptInfo)
        ptInfo = decodedPTInfo?.isEmpty == true ? nil : decodedPTInfo
    }

    func toEntity() -> TraineeActiveDateDetailEntity {
        .init(
            date: date,
            sessionInfo: ptInfo?.toEntity(),
            records: diets.map { $0.toEntity() }
        )
    }
}

struct PTInfoResDTO: Decodable {
    let trainerName: String?
    let trainerProfileImage: String?
    let session: Int?
    let lessonStart: String?
    let lessonEnd: String?

    var isEmpty: Bool {
        trainerName == nil &&
        trainerProfileImage == nil &&
        session == nil &&
        lessonStart == nil &&
        lessonEnd == nil
    }

    func toEntity() -> WorkoutListItemEntity? {
        guard !isEmpty else { return nil }
        return .init(
            id: Int.random(in: 1...10000),
            currentCount: session ?? 0,
            startDate: lessonStart?.toDate(format: .ISO8601),
            endDate: lessonEnd?.toDate(format: .ISO8601),
            trainerProfileImageUrl: trainerProfileImage,
            trainerName: trainerName ?? "",
            hasRecord: false
        )
    }
}

struct DietResDTO: Decodable {
    let dietId: Int
    let date: String
    let dietImageUrl: String?
    let dietType: DietTypeResDTO
    let memo: String

    func toEntity() -> RecordListItemEntity {
        .init(
            id: dietId,
            type: dietType.toEntity(),
            date: date.toDate(format: .ISO8601),
            title: memo,
            hasFeedBack: false,
            imageUrl: dietImageUrl
        )
    }
}

enum DietTypeResDTO: String, Decodable {
    case breakfast = "BREAKFAST"
    case lunch = "LUNCH"
    case dinner = "DINNER"
    case snack = "SNACK"
    case unknown = ""

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue: String = try container.decode(String.self)
        self = DietTypeResDTO(rawValue: rawValue) ?? .unknown
    }

    func toEntity() -> RecordType? {
        let dietType: DietType? = {
            switch self {
            case .breakfast:
                return .breakfast
            case .lunch:
                return .lunch
            case .dinner:
                return .dinner
            case .snack:
                return .snack
            case .unknown:
                return nil
            }
        }()

        guard let dietType else { return nil }
        return .diet(type: dietType)
    }
}
