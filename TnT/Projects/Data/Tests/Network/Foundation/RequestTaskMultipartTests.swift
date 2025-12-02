//
//  RequestTaskMultipartTests.swift
//  DataTests
//
//  Created by 박민서 on 12/2/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import XCTest
@testable import Data

final class RequestTaskMultipartTests: XCTestCase {
    func test_uploadMultipart_preservesJSONFileAndAdditionalFields() throws {
        let request: URLRequest = URLRequest(url: URL(string: "https://example.com/upload")!)
        let task: RequestTask = .uploadMultipart(
            jsons: [
                .init(jsonName: "request", json: MultipartPayload(name: "민서", count: 2))
            ],
            files: [
                .init(
                    fieldName: "profileImage",
                    fileName: "profile.txt",
                    mimeType: "text/plain",
                    data: Data("file-body".utf8)
                )
            ],
            additionalFields: ["traceId": "trace-123"]
        )

        let configuredRequest: URLRequest = try task.configureURLRequest(request)
        let contentType: String? = configuredRequest.value(forHTTPHeaderField: "Content-Type")
        let body: String = try XCTUnwrap(String(data: try XCTUnwrap(configuredRequest.httpBody), encoding: .utf8))

        XCTAssertTrue(contentType?.hasPrefix("multipart/form-data; boundary=Boundary-") == true)
        XCTAssertTrue(body.contains("Content-Disposition: form-data; name=\"traceId\""))
        XCTAssertTrue(body.contains("trace-123"))
        XCTAssertTrue(body.contains("Content-Disposition: form-data; name=\"request\""))
        XCTAssertTrue(body.contains("Content-Type: application/json"))
        XCTAssertTrue(body.contains("\"name\":\"민서\""))
        XCTAssertTrue(body.contains("\"count\":2"))
        XCTAssertTrue(body.contains("Content-Disposition: form-data; name=\"profileImage\"; filename=\"profile.txt\""))
        XCTAssertTrue(body.contains("Content-Type: text/plain"))
        XCTAssertTrue(body.contains("file-body"))
        XCTAssertTrue(body.hasSuffix("--\r\n"))
    }
}

private struct MultipartPayload: Encodable {
    let name: String
    let count: Int
}
