//
//  TraineeActiveDateListResponseDTO.swift
//  Data
//
//  Created by 박민서 on 11/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct GetActiveDateListResDTO: Decodable {
    let ptLessonDates: [String]

    func toDates() -> [Date] {
        ptLessonDates.compactMap { $0.toDate(format: .yyyyMMdd) }
    }
}
