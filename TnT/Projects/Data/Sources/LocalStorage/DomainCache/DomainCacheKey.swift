//
//  DomainCacheKey.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import CryptoKit

struct DomainCacheKey: Sendable {
    let namespace: String
    private let components: [String]

    init(namespace: String, components: [String]) {
        self.namespace = namespace
        self.components = components
    }

    var fileName: String {
        ([namespaceStorageIdentifier] + components).joined(separator: "__") + ".json"
    }

    var namespaceFilePrefix: String {
        "\(namespaceStorageIdentifier)__"
    }

    var namespaceStorageIdentifier: String {
        Self.namespaceStorageIdentifier(namespace)
    }

    var legacyNamespaceFilePrefix: String {
        "\(Self.safeComponent(namespace))__"
    }

    static func safeComponent(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
    }

    static func isCurrentNamespaceStorageIdentifier(_ value: String) -> Bool {
        guard value.hasPrefix("v2-") else { return false }
        let digest: Substring = value.dropFirst(3)
        return digest.count == 64 && digest.allSatisfy { character in
            character.isNumber || "abcdef".contains(character)
        }
    }

    private static func namespaceStorageIdentifier(_ namespace: String) -> String {
        let digest: SHA256.Digest = SHA256.hash(data: Data(namespace.utf8))
        let hexDigest: String = digest.map { String(format: "%02x", $0) }.joined()
        return "v2-\(hexDigest)"
    }
}
