//
//  DomainCacheBackendBenchmarkTests.swift
//  DataTests
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import XCTest
@testable import Data

final class DomainCacheBackendBenchmarkTests: XCTestCase {
    func test_generateBackendMicroBenchmarkJSONWhenOutputPathIsSet() async throws {
        guard let outputPath: String = ProcessInfo.processInfo.environment["TNT_DOMAIN_CACHE_BACKEND_BENCHMARK_OUTPUT"],
              outputPath.isEmpty == false else {
            throw XCTSkip("Set TNT_DOMAIN_CACHE_BACKEND_BENCHMARK_OUTPUT to write domain cache backend micro-benchmark JSON.")
        }

        let outputURL: URL = URL(fileURLWithPath: outputPath)
        let tempRoot: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("DomainCacheBackendBenchmarkTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        var coreDataContainer: DomainCacheContainer?
        addTeardownBlock {
            try? coreDataContainer?.closePersistentStores()
            try? FileManager.default.removeItem(at: tempRoot)
        }

        let policy: DomainCachePolicy = .init(
            directoryName: "DomainCacheBenchmark",
            maxEntryCount: 30,
            maxSnapshotAge: 60 * 60
        )
        let iterations: Int = 60
        let jsonDirectory: URL = tempRoot.appendingPathComponent("json", isDirectory: true)
        let coreDataDirectory: URL = tempRoot.appendingPathComponent("core-data", isDirectory: true)
        let coreDataStoreURL: URL = coreDataDirectory.appendingPathComponent("DomainCache.sqlite")

        let jsonResult: BackendBenchmarkResult = try await benchmarkJSONStore(
            baseDirectory: jsonDirectory,
            policy: policy,
            iterations: iterations
        )

        let coreDataResult: BackendBenchmarkResult = try await benchmarkCoreDataDiskStore(
            storeURL: coreDataStoreURL,
            policy: policy,
            iterations: iterations,
            containerSink: { coreDataContainer = $0 }
        )

        let report: DomainCacheBackendBenchmarkReport = .init(
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            environment: .current,
            iterations: iterations,
            backends: .init(json: jsonResult, coreDataDisk: coreDataResult),
            notes: [
                "Backend micro-benchmark evidence only; this does not represent user-flow performance.",
                "CoreDataDomainSnapshotStore remains an opt-in experiment backend and is not the production default.",
                "JSONFileDomainSnapshotStore remains the default DomainSnapshotStoring backend."
            ]
        )

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder: JSONEncoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data = try encoder.encode(report)
        try data.write(to: outputURL, options: .atomic)

        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
    }
}

private extension DomainCacheBackendBenchmarkTests {
    func benchmarkJSONStore(
        baseDirectory: URL,
        policy: DomainCachePolicy,
        iterations: Int
    ) async throws -> BackendBenchmarkResult {
        let setup: TimedValue<JSONFileDomainSnapshotStore> = measureDuration {
            JSONFileDomainSnapshotStore(baseDirectory: baseDirectory)
        }
        let store: JSONFileDomainSnapshotStore = setup.value
        let timings: StoreTimings = try await measureStoreTimings(store: store, policy: policy, iterations: iterations)
        let diskSize: DiskSizeResult = diskSizeResult(for: baseDirectory)

        return BackendBenchmarkResult(
            setupDurationSeconds: setup.duration,
            saveDurationSeconds: timings.saveDuration,
            loadDurationSeconds: timings.loadDuration,
            cleanupDurationSeconds: timings.cleanupDuration,
            diskSizeBytes: diskSize.bytes,
            diskSizeUnavailableReason: diskSize.unavailableReason
        )
    }

    func benchmarkCoreDataDiskStore(
        storeURL: URL,
        policy: DomainCachePolicy,
        iterations: Int,
        containerSink: (DomainCacheContainer) -> Void
    ) async throws -> BackendBenchmarkResult {
        let setup: TimedValue<(DomainCacheContainer, CoreDataDomainSnapshotStore)> = try measureDuration {
            let container: DomainCacheContainer = try .diskBacked(storeURL: storeURL)
            return (container, CoreDataDomainSnapshotStore(container: container))
        }
        let container: DomainCacheContainer = setup.value.0
        let store: CoreDataDomainSnapshotStore = setup.value.1
        containerSink(container)

        let timings: StoreTimings = try await measureStoreTimings(store: store, policy: policy, iterations: iterations)
        try container.closePersistentStores()
        let diskSize: DiskSizeResult = diskSizeResult(for: storeURL.deletingLastPathComponent())

        return BackendBenchmarkResult(
            setupDurationSeconds: setup.duration,
            saveDurationSeconds: timings.saveDuration,
            loadDurationSeconds: timings.loadDuration,
            cleanupDurationSeconds: timings.cleanupDuration,
            diskSizeBytes: diskSize.bytes,
            diskSizeUnavailableReason: diskSize.unavailableReason
        )
    }

    func measureStoreTimings(
        store: any DomainSnapshotStoring,
        policy: DomainCachePolicy,
        iterations: Int
    ) async throws -> StoreTimings {
        let namespace: String = "benchmark-\(UUID().uuidString)"
        let now: Date = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshots: [(key: DomainCacheKey, snapshot: BenchmarkSnapshot)] = (0..<iterations).map { index in
            (
                DomainCacheKey(namespace: namespace, components: ["snapshot", "\(index)"]),
                BenchmarkSnapshot(
                    savedAt: now.addingTimeInterval(TimeInterval(index)),
                    value: "value-\(index)",
                    payload: String(repeating: "payload-\(index)-", count: 8)
                )
            )
        }

        let saveDuration: TimeInterval = try await measureAsyncDuration {
            for item in snapshots {
                try await store.saveSnapshot(item.snapshot, key: item.key, policy: policy)
            }
        }

        let loadDuration: TimeInterval = try await measureAsyncDuration {
            for item in snapshots {
                let loaded: DomainCacheEnvelope<BenchmarkSnapshot>? = try await store.loadSnapshot(
                    BenchmarkSnapshot.self,
                    key: item.key,
                    policy: policy
                )
                XCTAssertEqual(loaded?.snapshot.value, item.snapshot.value)
            }
        }

        let cleanupDuration: TimeInterval = try await measureAsyncDuration {
            try await store.cleanupSnapshots(namespace: namespace, policy: policy, now: now.addingTimeInterval(120))
        }

        return StoreTimings(
            saveDuration: saveDuration,
            loadDuration: loadDuration,
            cleanupDuration: cleanupDuration
        )
    }
}

private struct BenchmarkSnapshot: DomainCacheSnapshot, Equatable {
    let savedAt: Date
    let value: String
    let payload: String
}

private struct DomainCacheBackendBenchmarkReport: Encodable {
    let generatedAt: String
    let environment: BenchmarkEnvironment
    let iterations: Int
    let backends: BackendBenchmarkResults
    let notes: [String]
}

private struct BenchmarkEnvironment: Encodable {
    let osVersion: String
    let processName: String
    let simulatorDeviceName: String?
    let simulatorRuntimeVersion: String?

    static var current: BenchmarkEnvironment {
        let processInfo: ProcessInfo = .processInfo
        let environment: [String: String] = processInfo.environment
        return BenchmarkEnvironment(
            osVersion: processInfo.operatingSystemVersionString,
            processName: processInfo.processName,
            simulatorDeviceName: environment["SIMULATOR_DEVICE_NAME"],
            simulatorRuntimeVersion: environment["SIMULATOR_RUNTIME_VERSION"]
        )
    }
}

private struct BackendBenchmarkResults: Encodable {
    let json: BackendBenchmarkResult
    let coreDataDisk: BackendBenchmarkResult
}

private struct BackendBenchmarkResult: Encodable {
    let setupDurationSeconds: TimeInterval
    let saveDurationSeconds: TimeInterval
    let loadDurationSeconds: TimeInterval
    let cleanupDurationSeconds: TimeInterval
    let diskSizeBytes: Int64?
    let diskSizeUnavailableReason: String?
}

private struct StoreTimings {
    let saveDuration: TimeInterval
    let loadDuration: TimeInterval
    let cleanupDuration: TimeInterval
}

private struct TimedValue<Value> {
    let value: Value
    let duration: TimeInterval
}

private struct DiskSizeResult {
    let bytes: Int64?
    let unavailableReason: String?
}

private func measureDuration<Value>(_ operation: () throws -> Value) rethrows -> TimedValue<Value> {
    let start: Date = Date()
    let value: Value = try operation()
    return TimedValue(value: value, duration: Date().timeIntervalSince(start))
}

private func measureAsyncDuration(_ operation: () async throws -> Void) async rethrows -> TimeInterval {
    let start: Date = Date()
    try await operation()
    return Date().timeIntervalSince(start)
}

private func diskSizeResult(for url: URL) -> DiskSizeResult {
    guard FileManager.default.fileExists(atPath: url.path) else {
        return DiskSizeResult(bytes: nil, unavailableReason: "Path does not exist: \(url.path)")
    }

    do {
        let size: Int64 = try directorySizeBytes(at: url)
        return DiskSizeResult(bytes: size, unavailableReason: nil)
    } catch {
        return DiskSizeResult(bytes: nil, unavailableReason: String(describing: error))
    }
}

private func directorySizeBytes(at url: URL) throws -> Int64 {
    let resourceKeys: Set<URLResourceKey> = [.isRegularFileKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey]
    guard let enumerator: FileManager.DirectoryEnumerator = FileManager.default.enumerator(
        at: url,
        includingPropertiesForKeys: Array(resourceKeys)
    ) else {
        throw CocoaError(.fileReadUnknown)
    }

    var totalBytes: Int64 = 0
    for case let fileURL as URL in enumerator {
        let values: URLResourceValues = try fileURL.resourceValues(forKeys: resourceKeys)
        guard values.isRegularFile == true else { continue }
        let size: Int = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0
        totalBytes += Int64(size)
    }
    return totalBytes
}
