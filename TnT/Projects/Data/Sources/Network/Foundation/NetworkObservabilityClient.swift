//
//  NetworkObservabilityClient.swift
//  Data
//
//  Created by 박민서 on 12/4/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct NetworkObservationEvent: Equatable {
    let name: String
    let attributes: [String: String]
}

struct NetworkObservabilityClient {
    let emit: (NetworkObservationEvent) throws -> Void

    static let noop: NetworkObservabilityClient = .init(emit: { _ in })
}

enum NetworkObservationEventFactory {
    static func start(target: TargetType) -> NetworkObservationEvent {
        NetworkObservationEvent(
            name: "network.request.start",
            attributes: requestAttributes(target: target)
        )
    }

    static func success(target: TargetType) -> NetworkObservationEvent {
        NetworkObservationEvent(
            name: "network.request.success",
            attributes: requestAttributes(target: target)
        )
    }

    static func failure(target: TargetType, error: NetworkError) -> NetworkObservationEvent {
        var attributes: [String: String] = requestAttributes(target: target)
        attributes["error.kind"] = error.kind

        if let statusCode: Int = error.statusCode {
            attributes["error.code"] = String(statusCode)
        }

        return NetworkObservationEvent(
            name: "network.request.failure",
            attributes: attributes
        )
    }

    static func requestAttributes(target: TargetType) -> [String: String] {
        [
            "http.method": target.method.rawValue,
            "url.host": target.baseURL.host ?? "",
            "url.path_template": sanitizedPathTemplate(target.path)
        ]
    }

    static func sanitizedPathTemplate(_ path: String) -> String {
        let hasLeadingSlash: Bool = path.hasPrefix("/")
        let segments: [String] = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { segment in
                sanitize(segment: String(segment))
            }

        let joinedPath: String = segments.joined(separator: "/")
        return hasLeadingSlash ? "/\(joinedPath)" : joinedPath
    }

    private static func sanitize(segment: String) -> String {
        if Int(segment) != nil {
            return "{id}"
        }

        if segment.contains(where: { $0.isNumber }) {
            return "{value}"
        }

        return segment
    }
}
