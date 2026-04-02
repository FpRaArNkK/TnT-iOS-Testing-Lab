//
//  CachedRemoteImage.swift
//  Presentation
//
//  Created by 박민서 on 2/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import CryptoKit
import SwiftUI
import UIKit

enum CachedRemoteImagePhase {
    case empty
    case success(Image)
    case failure(Error)
}

struct RemoteImageMetricEvent: Equatable, Sendable {
    let name: String
    let attributes: [String: String]
}

struct RemoteImageMetricsRecorder: Sendable {
    let record: @Sendable (RemoteImageMetricEvent) -> Void

    static let noop: RemoteImageMetricsRecorder = .init(record: { _ in })
    static let performanceIfEnabled: RemoteImageMetricsRecorder = .init { event in
        PerformanceMetricLog.emit(
            kind: "image",
            name: event.name,
            attributes: event.attributes
        )
    }
}

struct CachedRemoteImage<Content: View>: View {
    private let url: URL?
    private let transaction: Transaction
    private let content: (CachedRemoteImagePhase) -> Content

    @State private var phase: CachedRemoteImagePhase = .empty

    init(
        url: URL?,
        transaction: Transaction = Transaction(),
        @ViewBuilder content: @escaping (CachedRemoteImagePhase) -> Content
    ) {
        self.url = url
        self.transaction = transaction
        self.content = content
    }

    var body: some View {
        content(phase)
            .task(id: url) {
                await loadImage()
            }
    }
}

private extension CachedRemoteImage {
    @MainActor
    func loadImage() async {
        guard let url else {
            phase = .empty
            return
        }

        phase = .empty

        do {
            let uiImage: UIImage = try await RemoteImagePipeline.shared.image(for: url)
            guard !Task.isCancelled else { return }
            withTransaction(transaction) {
                phase = .success(Image(uiImage: uiImage))
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            withTransaction(transaction) {
                phase = .failure(error)
            }
        }
    }
}

actor RemoteImagePipeline {
    static let shared: RemoteImagePipeline = .init(metricsRecorder: .performanceIfEnabled)

    private let memoryCache: NSCache<NSURL, UIImage>
    private let diskStore: RemoteImageDiskStore
    private let maxDiskCacheAge: TimeInterval
    private let maxDiskCacheBytes: Int
    private let now: @Sendable () -> Date
    private let metricsRecorder: RemoteImageMetricsRecorder
    private let fetchData: @Sendable (URL) async throws -> (Data, URLResponse)
    private var inFlightTasks: [URL: Task<UIImage, Error>] = [:]

    init(
        memoryCache: NSCache<NSURL, UIImage> = NSCache<NSURL, UIImage>(),
        diskStore: RemoteImageDiskStore = .live,
        maxDiskCacheAge: TimeInterval = 60 * 60 * 24 * 7,
        maxDiskCacheBytes: Int = 100 * 1024 * 1024,
        now: @escaping @Sendable () -> Date = { Date() },
        metricsRecorder: RemoteImageMetricsRecorder = .noop,
        fetchData: @escaping @Sendable (URL) async throws -> (Data, URLResponse) = { url in
            try await URLSession.shared.data(from: url)
        }
    ) {
        memoryCache.countLimit = 100
        memoryCache.totalCostLimit = 50 * 1024 * 1024
        self.memoryCache = memoryCache
        self.diskStore = diskStore
        self.maxDiskCacheAge = maxDiskCacheAge
        self.maxDiskCacheBytes = maxDiskCacheBytes
        self.now = now
        self.metricsRecorder = metricsRecorder
        self.fetchData = fetchData
    }

    func image(for url: URL) async throws -> UIImage {
        let startedAt: Date = now()

        if let cachedImage: UIImage = memoryCache.object(forKey: url as NSURL) {
            recordMetric(
                name: "image.cache.hit",
                attributes: [
                    "cache.source": "memory",
                    "duration_ms": durationMilliseconds(since: startedAt)
                ]
            )
            return cachedImage
        }

        if let task: Task<UIImage, Error> = inFlightTasks[url] {
            recordMetric(
                name: "image.request.coalesced",
                attributes: ["cache.source": "in_flight"]
            )
            return try await task.value
        }

        let task: Task<UIImage, Error> = Task {
            try await loadImage(for: url, startedAt: startedAt)
        }
        inFlightTasks[url] = task
        defer { inFlightTasks[url] = nil }

        return try await task.value
    }
}

private extension RemoteImagePipeline {
    func loadImage(for url: URL, startedAt: Date) async throws -> UIImage {
        if let data: Data = try? diskStore.data(
            for: url,
            maxAge: maxDiskCacheAge,
            now: now()
        ) {
            if let image: UIImage = UIImage(data: data) {
                memoryCache.setObject(image, forKey: url as NSURL, cost: memoryCost(for: image, fallbackData: data))
                recordMetric(
                    name: "image.cache.hit",
                    attributes: [
                        "cache.source": "disk",
                        "response.body_bytes": String(data.count),
                        "duration_ms": durationMilliseconds(since: startedAt)
                    ]
                )
                return image
            }
            try? diskStore.removeData(for: url)
            recordMetric(
                name: "image.cache.invalid",
                attributes: ["cache.source": "disk"]
            )
        }

        recordMetric(
            name: "image.cache.miss",
            attributes: ["cache.source": "memory_and_disk"]
        )

        let (data, response): (Data, URLResponse) = try await fetchData(url)
        if let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        guard let image: UIImage = UIImage(data: data) else {
            try? diskStore.removeData(for: url)
            throw URLError(.cannotDecodeContentData)
        }

        try? diskStore.save(data, for: url, now: now())
        try? diskStore.cleanup(maxAge: maxDiskCacheAge, maxSizeBytes: maxDiskCacheBytes, now: now())
        memoryCache.setObject(image, forKey: url as NSURL, cost: memoryCost(for: image, fallbackData: data))
        recordMetric(
            name: "image.request.success",
            attributes: [
                "cache.source": "network",
                "response.body_bytes": String(data.count),
                "duration_ms": durationMilliseconds(since: startedAt)
            ]
        )
        return image
    }

    func recordMetric(name: String, attributes: [String: String]) {
        metricsRecorder.record(.init(name: name, attributes: attributes))
    }

    func memoryCost(for image: UIImage, fallbackData: Data) -> Int {
        guard let cgImage: CGImage = image.cgImage else {
            return fallbackData.count
        }
        return cgImage.bytesPerRow * cgImage.height
    }

    func durationMilliseconds(since startedAt: Date) -> String {
        let elapsed: TimeInterval = max(0, now().timeIntervalSince(startedAt))
        return String(Int(elapsed * 1_000))
    }
}

struct RemoteImageDiskStore: @unchecked Sendable {
    let data: (URL, TimeInterval, Date) throws -> Data?
    let save: (Data, URL, Date) throws -> Void
    let remove: (URL) throws -> Void
    let cleanupStorage: (TimeInterval, Int, Date) throws -> Void

    func data(for url: URL, maxAge: TimeInterval, now: Date) throws -> Data? {
        try data(url, maxAge, now)
    }

    func save(_ data: Data, for url: URL, now: Date) throws {
        try save(data, url, now)
    }

    func removeData(for url: URL) throws {
        try remove(url)
    }

    func cleanup(maxAge: TimeInterval, maxSizeBytes: Int, now: Date) throws {
        try cleanupStorage(maxAge, maxSizeBytes, now)
    }
}

extension RemoteImageDiskStore {
    static let live: RemoteImageDiskStore = .live()

    static func live(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil
    ) -> RemoteImageDiskStore {
        let baseDirectory: URL = baseDirectory
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory: URL = baseDirectory.appendingPathComponent("RemoteImageCache", isDirectory: true)

        func fileURL(for url: URL) -> URL {
            let fileName: String = SHA256.hash(data: Data(url.absoluteString.utf8))
                .map { String(format: "%02x", $0) }
                .joined()
            return directory.appendingPathComponent(fileName)
        }

        func isExpired(_ fileURL: URL, maxAge: TimeInterval, now: Date) -> Bool {
            let modificationDate: Date? = try? fileURL.resourceValues(
                forKeys: [.contentModificationDateKey]
            ).contentModificationDate
            guard let modificationDate else { return false }
            return now.timeIntervalSince(modificationDate) > maxAge
        }

        func updateAccessDate(for fileURL: URL, date: Date) {
            try? (fileURL as NSURL).setResourceValue(
                date,
                forKey: .contentAccessDateKey
            )
        }

        func cacheFileMetadata(now: Date) throws -> [(url: URL, size: Int, lastAccessedAt: Date)] {
            guard fileManager.fileExists(atPath: directory.path) else { return [] }
            let fileURLs: [URL] = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [
                    .contentAccessDateKey,
                    .contentModificationDateKey,
                    .fileSizeKey
                ]
            )

            return fileURLs.compactMap { fileURL in
                guard let values: URLResourceValues = try? fileURL.resourceValues(
                    forKeys: [
                        .contentAccessDateKey,
                        .contentModificationDateKey,
                        .fileSizeKey
                    ]
                ) else {
                    return nil
                }

                return (
                    fileURL,
                    values.fileSize ?? 0,
                    values.contentAccessDate ?? values.contentModificationDate ?? now
                )
            }
        }

        return .init(
            data: { url, maxAge, now in
                let fileURL: URL = fileURL(for: url)
                guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
                guard !isExpired(fileURL, maxAge: maxAge, now: now) else {
                    try? fileManager.removeItem(at: fileURL)
                    return nil
                }
                let data: Data = try Data(contentsOf: fileURL)
                updateAccessDate(for: fileURL, date: now)
                return data
            },
            save: { data, url, now in
                try fileManager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true
                )
                let fileURL: URL = fileURL(for: url)
                try data.write(to: fileURL, options: .atomic)
                try? fileManager.setAttributes(
                    [.modificationDate: now],
                    ofItemAtPath: fileURL.path
                )
                updateAccessDate(for: fileURL, date: now)
            },
            remove: { url in
                let fileURL: URL = fileURL(for: url)
                guard fileManager.fileExists(atPath: fileURL.path) else { return }
                try fileManager.removeItem(at: fileURL)
            },
            cleanupStorage: { maxAge, maxSizeBytes, now in
                guard fileManager.fileExists(atPath: directory.path) else { return }

                var metadata: [(url: URL, size: Int, lastAccessedAt: Date)] = try cacheFileMetadata(now: now)
                for fileURL in metadata.map(\.url) where isExpired(fileURL, maxAge: maxAge, now: now) {
                    try? fileManager.removeItem(at: fileURL)
                }
                metadata = try cacheFileMetadata(now: now)

                let allowedSizeBytes: Int = max(0, maxSizeBytes)
                var totalSizeBytes: Int = metadata.reduce(0) { $0 + $1.size }
                guard totalSizeBytes > allowedSizeBytes else { return }

                let candidates: [(url: URL, size: Int, lastAccessedAt: Date)] = metadata
                    .sorted { $0.lastAccessedAt < $1.lastAccessedAt }

                for candidate in candidates {
                    guard totalSizeBytes > allowedSizeBytes else { break }
                    try? fileManager.removeItem(at: candidate.url)
                    totalSizeBytes -= candidate.size
                }
            }
        )
    }
}
