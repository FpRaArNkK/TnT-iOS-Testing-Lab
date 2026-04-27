//
//  CachedRemoteImage.swift
//  Presentation
//
//  Created by 박민서 on 2/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import CryptoKit
import Foundation
import SwiftUI
import UIKit

#if TNT_PERFORMANCE_VARIANTS
import os
#endif

enum CachedRemoteImagePhase {
    case empty
    case success(Image)
    case failure(Error)
}

struct CachedRemoteImageLoadState {
    private(set) var phase: CachedRemoteImagePhase = .empty
    private(set) var currentRequestID: UUID?

    mutating func beginRequest() -> UUID {
        let requestID: UUID = UUID()
        currentRequestID = requestID
        phase = .empty
        return requestID
    }

    mutating func clear() {
        currentRequestID = nil
        phase = .empty
    }

    @discardableResult
    mutating func complete(
        _ phase: CachedRemoteImagePhase,
        requestID: UUID
    ) -> Bool {
        guard currentRequestID == requestID else { return false }
        self.phase = phase
        return true
    }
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
        #if TNT_PERFORMANCE_VARIANTS
        RemoteImageCachePerformanceSignpost.record(event)
        #endif
    }
}

#if TNT_PERFORMANCE_VARIANTS
private enum RemoteImageCachePerformanceSignpost {
    private static let log: OSLog = OSLog(
        subsystem: "com.parkminseo.TnTTestingLab",
        category: .pointsOfInterest
    )

    static func record(_ event: RemoteImageMetricEvent) {
        os_signpost(
            .event,
            log: log,
            name: "RemoteImageCacheOutcome",
            "event=%{public}@ source=%{public}@ resource=%{public}@ run_id=%{public}@",
            event.name as NSString,
            (event.attributes["cache.source"] ?? "none") as NSString,
            (event.attributes["measurement.resource_id"] ?? "missing") as NSString,
            ProcessInfo.processInfo.environment["TNT_PERFORMANCE_MEASUREMENT_RUN_ID"] as NSString? ?? "missing"
        )
    }
}
#endif

struct RemoteImageCacheClient: Sendable {
    let purgeUserData: @Sendable () async throws -> Void

    static let noop: RemoteImageCacheClient = .init(purgeUserData: {})
}

private enum RemoteImageCacheClientKey: DependencyKey {
    static let liveValue: RemoteImageCacheClient = .init {
        try await RemoteImagePipeline.shared.purgeUserData()
    }
    static let testValue: RemoteImageCacheClient = .noop
}

extension DependencyValues {
    var remoteImageCacheClient: RemoteImageCacheClient {
        get { self[RemoteImageCacheClientKey.self] }
        set { self[RemoteImageCacheClientKey.self] = newValue }
    }
}

struct CachedRemoteImage<Content: View>: View {
    private let url: URL?
    private let transaction: Transaction
    private let measurementResourceID: String?
    private let content: (CachedRemoteImagePhase) -> Content

    @State private var loadState: CachedRemoteImageLoadState = .init()

    init(
        url: URL?,
        transaction: Transaction = Transaction(),
        measurementResourceID: String? = nil,
        @ViewBuilder content: @escaping (CachedRemoteImagePhase) -> Content
    ) {
        self.url = url
        self.transaction = transaction
        self.measurementResourceID = measurementResourceID
        self.content = content
    }

    var body: some View {
        content(loadState.phase)
            .task(id: url) {
                await loadImage()
            }
    }
}

private extension CachedRemoteImage {
    @MainActor
    func loadImage() async {
        guard let url else {
            loadState.clear()
            return
        }

        let requestID: UUID = loadState.beginRequest()

        do {
            let uiImage: UIImage = try await RemoteImagePipeline.shared.image(
                for: url,
                measurementResourceID: measurementResourceID
            )
            guard !Task.isCancelled else { return }
            withTransaction(transaction) {
                loadState.complete(
                    .success(Image(uiImage: uiImage)),
                    requestID: requestID
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            withTransaction(transaction) {
                loadState.complete(.failure(error), requestID: requestID)
            }
        }
    }
}

actor RemoteImagePipeline {
    private struct InFlightRequest {
        let generation: UInt
        let task: Task<UIImage, Error>
    }

    static let shared: RemoteImagePipeline = .init(metricsRecorder: .performanceIfEnabled)

    private let memoryCache: NSCache<NSURL, UIImage>
    private let diskStore: RemoteImageDiskStore
    private let maxDiskCacheAge: TimeInterval
    private let maxDiskCacheBytes: Int
    private let now: @Sendable () -> Date
    private let metricsRecorder: RemoteImageMetricsRecorder
    #if TNT_PERFORMANCE_VARIANTS
    private let urlCache: URLCache
    private var requestedURLs: Set<URL> = []
    #endif
    private let fetchData: @Sendable (URL) async throws -> (Data, URLResponse)
    private let shouldBypassCacheRead: @Sendable () -> Bool
    private var cacheGeneration: UInt = 0
    private var inFlightTasks: [URL: InFlightRequest] = [:]

    init(
        memoryCache: NSCache<NSURL, UIImage> = NSCache<NSURL, UIImage>(),
        diskStore: RemoteImageDiskStore = .live,
        maxDiskCacheAge: TimeInterval = 60 * 60 * 24 * 7,
        maxDiskCacheBytes: Int = 100 * 1024 * 1024,
        now: @escaping @Sendable () -> Date = { Date() },
        metricsRecorder: RemoteImageMetricsRecorder = .noop,
        fetchData: @escaping @Sendable (URL) async throws -> (Data, URLResponse) = RemoteImageTransport.fetch,
        shouldBypassCacheRead: @escaping @Sendable () -> Bool = {
            #if TNT_PERFORMANCE_VARIANTS
            ScreenUseCasePerformanceImageBypassGate.shared.shouldBypassCacheRead()
            #else
            false
            #endif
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
        #if TNT_PERFORMANCE_VARIANTS
        self.urlCache = .shared
        #endif
        self.fetchData = fetchData
        self.shouldBypassCacheRead = shouldBypassCacheRead
    }

    #if TNT_PERFORMANCE_VARIANTS
    init(
        memoryCache: NSCache<NSURL, UIImage> = NSCache<NSURL, UIImage>(),
        diskStore: RemoteImageDiskStore = .live,
        maxDiskCacheAge: TimeInterval = 60 * 60 * 24 * 7,
        maxDiskCacheBytes: Int = 100 * 1024 * 1024,
        now: @escaping @Sendable () -> Date = { Date() },
        metricsRecorder: RemoteImageMetricsRecorder = .noop,
        measurementURLCache: URLCache,
        fetchData: @escaping @Sendable (URL) async throws -> (Data, URLResponse),
        shouldBypassCacheRead: @escaping @Sendable () -> Bool = {
            ScreenUseCasePerformanceImageBypassGate.shared.shouldBypassCacheRead()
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
        self.urlCache = measurementURLCache
        self.fetchData = fetchData
        self.shouldBypassCacheRead = shouldBypassCacheRead
    }
    #endif

    func image(
        for url: URL,
        measurementResourceID: String? = nil
    ) async throws -> UIImage {
        #if TNT_PERFORMANCE_VARIANTS
        requestedURLs.insert(url)
        #endif
        let startedAt: Date = now()
        let bypassCacheRead: Bool = shouldBypassCacheRead()

        if !bypassCacheRead,
           let cachedImage: UIImage = memoryCache.object(forKey: url as NSURL) {
            recordMetric(
                name: "image.cache.hit",
                attributes: [
                    "cache.source": "memory",
                    "duration_ms": durationMilliseconds(since: startedAt)
                ],
                measurementResourceID: measurementResourceID
            )
            return cachedImage
        }

        if let request: InFlightRequest = inFlightTasks[url] {
            recordMetric(
                name: "image.request.coalesced",
                attributes: ["cache.source": "in_flight"],
                measurementResourceID: measurementResourceID
            )
            return try await request.task.value
        }

        let generation: UInt = cacheGeneration
        let task: Task<UIImage, Error> = Task {
            try await loadImage(
                for: url,
                startedAt: startedAt,
                generation: generation,
                bypassCacheRead: bypassCacheRead,
                measurementResourceID: measurementResourceID
            )
        }
        inFlightTasks[url] = .init(generation: generation, task: task)
        defer {
            if inFlightTasks[url]?.generation == generation {
                inFlightTasks[url] = nil
            }
        }

        return try await task.value
    }

    func purgeUserData() throws {
        cacheGeneration &+= 1
        inFlightTasks.values.forEach { $0.task.cancel() }
        inFlightTasks.removeAll()
        memoryCache.removeAllObjects()
        try diskStore.removeAllData()
    }

    #if TNT_PERFORMANCE_VARIANTS
    func resetForPerformanceMeasurement() throws {
        try purgeUserData()
        requestedURLs.forEach { url in
            urlCache.removeCachedResponse(for: URLRequest(url: url))
        }
        urlCache.removeAllCachedResponses()
        requestedURLs.removeAll()
        recordMetric(name: "image.cache.reset", attributes: [:])
    }
    #endif
}

enum RemoteImageTransport {
    private static let session: URLSession = URLSession(configuration: configuration())

    static func configuration() -> URLSessionConfiguration {
        let configuration: URLSessionConfiguration = .ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return configuration
    }

    static func request(for url: URL) -> URLRequest {
        var request: URLRequest = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    static func fetch(_ url: URL) async throws -> (Data, URLResponse) {
        try await session.data(for: request(for: url))
    }
}

private extension RemoteImagePipeline {
    func loadImage(
        for url: URL,
        startedAt: Date,
        generation: UInt,
        bypassCacheRead: Bool,
        measurementResourceID: String?
    ) async throws -> UIImage {
        if !bypassCacheRead,
           let data: Data = try? diskStore.data(
            for: url,
            maxAge: maxDiskCacheAge,
            now: now()
        ) {
            if let image: UIImage = materializeImage(data, for: url) {
                memoryCache.setObject(image, forKey: url as NSURL, cost: memoryCost(for: image, fallbackData: data))
                recordMetric(
                    name: "image.cache.hit",
                    attributes: [
                        "cache.source": "disk",
                        "response.body_bytes": String(data.count),
                        "duration_ms": durationMilliseconds(since: startedAt)
                    ],
                    measurementResourceID: measurementResourceID
                )
                return image
            }
            try? diskStore.removeData(for: url)
            recordMetric(
                name: "image.cache.invalid",
                attributes: ["cache.source": "disk"],
                measurementResourceID: measurementResourceID
            )
        }

        if bypassCacheRead {
            recordMetric(
                name: "image.cache.bypass",
                attributes: ["cache.source": "memory_and_disk"],
                measurementResourceID: measurementResourceID
            )
        } else {
            recordMetric(
                name: "image.cache.miss",
                attributes: ["cache.source": "memory_and_disk"],
                measurementResourceID: measurementResourceID
            )
        }

        #if TNT_PERFORMANCE_VARIANTS
        let requestSignpostID: OSSignpostID = ImagePerformanceSignpost.beginImageRequest(
            resourceID: resourceIdentity(for: url)
        )
        defer { ImagePerformanceSignpost.endImageRequest(signpostID: requestSignpostID) }
        #endif
        let (data, response): (Data, URLResponse) = try await fetchData(url)
        guard generation == cacheGeneration, !Task.isCancelled else {
            throw CancellationError()
        }
        if let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        guard let image: UIImage = materializeImage(data, for: url) else {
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
            ],
            measurementResourceID: measurementResourceID
        )
        return image
    }

    func recordMetric(
        name: String,
        attributes: [String: String],
        measurementResourceID: String? = nil
    ) {
        var attributes: [String: String] = attributes
        if let measurementResourceID {
            attributes["measurement.resource_id"] = measurementResourceID
        }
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

    func materializeImage(_ data: Data, for url: URL) -> UIImage? {
        #if TNT_PERFORMANCE_VARIANTS
        let signpostID: OSSignpostID = ImagePerformanceSignpost.beginImageDataMaterialization(
            resourceID: resourceIdentity(for: url)
        )
        defer { ImagePerformanceSignpost.endImageDataMaterialization(signpostID: signpostID) }
        #endif
        return UIImage(data: data)
    }

    #if TNT_PERFORMANCE_VARIANTS
    func resourceIdentity(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8))
            .prefix(8)
            .map { String(format: "%02x", $0) }
            .joined()
    }
    #endif
}

struct RemoteImageDiskStore: @unchecked Sendable {
    let data: (URL, TimeInterval, Date) throws -> Data?
    let save: (Data, URL, Date) throws -> Void
    let remove: (URL) throws -> Void
    let cleanupStorage: (TimeInterval, Int, Date) throws -> Void
    let removeAllStorage: () throws -> Void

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

    func removeAllData() throws {
        try removeAllStorage()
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

        let data: (URL, TimeInterval, Date) throws -> Data? = { url, maxAge, now in
            let fileURL: URL = fileURL(for: url)
            guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
            guard !isExpired(fileURL, maxAge: maxAge, now: now) else {
                try? fileManager.removeItem(at: fileURL)
                return nil
            }
            let data: Data = try Data(contentsOf: fileURL)
            updateAccessDate(for: fileURL, date: now)
            return data
        }
        let save: (Data, URL, Date) throws -> Void = { data, url, now in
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
        }
        let remove: (URL) throws -> Void = { url in
            let fileURL: URL = fileURL(for: url)
            guard fileManager.fileExists(atPath: fileURL.path) else { return }
            try fileManager.removeItem(at: fileURL)
        }
        let cleanupStorage: (TimeInterval, Int, Date) throws -> Void = { maxAge, maxSizeBytes, now in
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

        return .init(
            data: data,
            save: save,
            remove: remove,
            cleanupStorage: cleanupStorage,
            removeAllStorage: {
                guard fileManager.fileExists(atPath: directory.path) else { return }
                try fileManager.removeItem(at: directory)
            }
        )
    }
}
