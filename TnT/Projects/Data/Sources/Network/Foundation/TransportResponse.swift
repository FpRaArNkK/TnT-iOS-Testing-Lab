//
//  TransportResponse.swift
//  Data
//
//  Created by 박민서 on 11/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct EmptyResponse: Decodable {
}

struct ErrorResponse: Decodable {
    let message: String
}
