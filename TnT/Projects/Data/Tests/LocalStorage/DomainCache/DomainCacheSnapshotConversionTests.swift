//
//  DomainCacheSnapshotConversionTests.swift
//  DataTests
//
//  Created by 박민서 on 3/26/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Data
@testable import Domain

final class DomainCacheSnapshotConversionTests: XCTestCase {
    func test_traineeStore_rejectsActiveDateListWhenAnyCachedDateIsInvalid() async throws {
        let baseDirectory: URL = try makeCacheDirectory(named: "TraineeDomainCache")
        let key: DomainCacheKey = .init(
            namespace: "session-A",
            components: [
                "active-date-list",
                DomainCacheKey.safeComponent("2025-01-01"),
                DomainCacheKey.safeComponent("2025-01-31")
            ]
        )
        try Data(#"{"savedAt":"2026-03-25T00:00:00Z","dates":["20250117","invalid"]}"#.utf8)
            .write(
                to: baseDirectory
                    .appendingPathComponent("TraineeDomainCache", isDirectory: true)
                    .appendingPathComponent(key.fileName)
            )
        let sut: TraineeDomainCacheStore = TraineeDomainCacheStore(baseDirectory: baseDirectory)

        let result: [Date]? = try await sut.loadActiveDateList(
            namespace: "session-A",
            startDate: "2025-01-01",
            endDate: "2025-01-31",
            maxAge: nil
        )

        XCTAssertNil(result)
    }

    func test_trainerStore_rejectsMonthlyLessonListWhenAnyCachedDateIsInvalid() async throws {
        let baseDirectory: URL = try makeCacheDirectory(named: "TrainerDomainCache")
        let key: DomainCacheKey = .init(
            namespace: "session-A",
            components: ["monthly-lesson-list", "2026", "3"]
        )
        try Data(
            #"{"savedAt":"2026-03-25T00:00:00Z","lessons":[{"date":"20260324","count":1},{"date":"invalid","count":2}]}"#.utf8
        ).write(
            to: baseDirectory
                .appendingPathComponent("TrainerDomainCache", isDirectory: true)
                .appendingPathComponent(key.fileName)
        )
        let sut: TrainerDomainCacheStore = TrainerDomainCacheStore(baseDirectory: baseDirectory)

        let result: [DailyLessonCountEntity]? = try await sut.loadMonthlyLessonList(
            namespace: "session-A",
            year: 2026,
            month: 7,
            maxAge: nil
        )

        XCTAssertNil(result)
    }

    private func makeCacheDirectory(named directoryName: String) throws -> URL {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("DomainCacheSnapshotConversionTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        try FileManager.default.createDirectory(
            at: baseDirectory.appendingPathComponent(directoryName, isDirectory: true),
            withIntermediateDirectories: true
        )
        return baseDirectory
    }
}
