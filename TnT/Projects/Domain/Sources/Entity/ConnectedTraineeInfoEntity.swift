//
//  ConnectedTraineeInfoEntity.swift
//  Domain
//
//  Created by 박민서 on 11/23/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

public struct ConnectedTraineeInfoEntity: Equatable, Sendable {
    public let connectionInfo: ConnectionInfoEntity
    public let traineeProfile: ConnectedTraineeProfileEntity

    public init(
        connectionInfo: ConnectionInfoEntity,
        traineeProfile: ConnectedTraineeProfileEntity
    ) {
        self.connectionInfo = connectionInfo
        self.traineeProfile = traineeProfile
    }
}
