//
//  DomainCacheKey.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct DomainCacheKey: Sendable {
    let namespace: String
    private let components: [String]

    init(namespace: String, components: [String]) {
        self.namespace = namespace
        self.components = components
    }

    var fileName: String {
        ([Self.safeComponent(namespace)] + components).joined(separator: "__") + ".json"
    }

    var namespaceFilePrefix: String {
        "\(Self.safeComponent(namespace))__"
    }

    static func safeComponent(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
    }
}
