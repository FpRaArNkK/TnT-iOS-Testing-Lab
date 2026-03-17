//
//  CachedRemoteImageTests.swift
//  PresentationTests
//
//  Created by 박민서 on 2/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import UIKit
import XCTest
@testable import Presentation

final class CachedRemoteImageTests: XCTestCase {
    func test_image_returnsMemoryCacheOnSecondRequest() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)
        let url: URL = try makeURL()

        _ = try await sut.image(for: url)
        _ = try await sut.image(for: url)

        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 1)
    }

    func test_image_returnsDiskCacheAndPromotesToMemoryWithoutNetworkRequest() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore(data: try makePNGData())
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: Data("network".utf8))
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)

        _ = try await sut.image(for: try makeURL())

        XCTAssertEqual(diskStore.dataCallCount, 1)
        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 0)
    }

    func test_image_recordsNetworkAndMemoryCacheMetrics() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let metricsRecorder: RemoteImageMetricsRecorderSpy = RemoteImageMetricsRecorderSpy()
        let sut: RemoteImagePipeline = makeSUT(
            diskStore: diskStore,
            fetcher: fetcher,
            metricsRecorder: metricsRecorder.recorder
        )
        let url: URL = try makeURL()

        _ = try await sut.image(for: url)
        _ = try await sut.image(for: url)

        let events: [RemoteImageMetricEvent] = metricsRecorder.events()
        XCTAssertEqual(events.map(\.name), [
            "image.cache.miss",
            "image.request.success",
            "image.cache.hit"
        ])
        XCTAssertEqual(events[1].attributes["cache.source"], "network")
        XCTAssertEqual(events[1].attributes["response.body_bytes"], String(try makePNGData().count))
        XCTAssertNotNil(events[1].attributes["duration_ms"])
        XCTAssertEqual(events[2].attributes["cache.source"], "memory")
        XCTAssertNotNil(events[2].attributes["duration_ms"])
    }

    func test_image_recordsDiskCacheMetricWithByteCount() async throws {
        let cachedData: Data = try makePNGData()
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore(data: cachedData)
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: Data("network".utf8))
        let metricsRecorder: RemoteImageMetricsRecorderSpy = RemoteImageMetricsRecorderSpy()
        let sut: RemoteImagePipeline = makeSUT(
            diskStore: diskStore,
            fetcher: fetcher,
            metricsRecorder: metricsRecorder.recorder
        )

        _ = try await sut.image(for: try makeURL())

        let events: [RemoteImageMetricEvent] = metricsRecorder.events()
        XCTAssertEqual(events.map(\.name), ["image.cache.hit"])
        XCTAssertEqual(events[0].attributes["cache.source"], "disk")
        XCTAssertEqual(events[0].attributes["response.body_bytes"], String(cachedData.count))
        XCTAssertNotNil(events[0].attributes["duration_ms"])
    }

    func test_image_coalescesConcurrentSameURLRequests() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(
            data: try makePNGData(),
            delay: 50_000_000
        )
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)
        let url: URL = try makeURL()

        async let first: UIImage = sut.image(for: url)
        async let second: UIImage = sut.image(for: url)
        _ = try await (first, second)

        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 1)
    }

    func test_image_loadsNewURLAfterPreviousURLRequestIsCancelled() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let firstURL: URL = try makeURL(path: "first.png")
        let secondURL: URL = try makeURL(path: "second.png")
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(
            data: try makePNGData(),
            cancellationURLs: [firstURL]
        )
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)

        do {
            _ = try await sut.image(for: firstURL)
            XCTFail("Expected cancelled image request")
        } catch is CancellationError {
            let requestCount: Int = await fetcher.requestCount()
            XCTAssertEqual(requestCount, 1)
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        _ = try await sut.image(for: secondURL)

        let requestedURLs: [URL] = await fetcher.requestedURLs()
        XCTAssertEqual(requestedURLs, [firstURL, secondURL])
    }

    func test_image_throwsForNonSuccessHTTPResponse() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(
            data: Data(),
            statusCode: 500
        )
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)

        do {
            _ = try await sut.image(for: try makeURL())
            XCTFail("Expected bad server response")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .badServerResponse)
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_image_removesCorruptDiskDataAndUsesNetworkImage() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore(data: Data("corrupt".utf8))
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)

        _ = try await sut.image(for: try makeURL())

        XCTAssertEqual(diskStore.removeCallCount, 1)
        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 1)
    }

    func test_image_doesNotSaveInvalidNetworkImageData() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(
            data: Data("not-image".utf8)
        )
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)

        do {
            _ = try await sut.image(for: try makeURL())
            XCTFail("Expected cannot decode image error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotDecodeContentData)
            XCTAssertEqual(diskStore.saveCallCount, 0)
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
    }

    func test_image_runsDiskCleanupWithAgeAndCapacityPolicyAfterNetworkSave() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let sut: RemoteImagePipeline = makeSUT(
            diskStore: diskStore,
            fetcher: fetcher,
            maxDiskCacheAge: 60 * 60,
            maxDiskCacheBytes: 1024
        )

        _ = try await sut.image(for: try makeURL())

        XCTAssertEqual(diskStore.saveCallCount, 1)
        XCTAssertEqual(diskStore.cleanupCallCount, 1)
        XCTAssertEqual(diskStore.lastCleanupMaxAge, 60 * 60)
        XCTAssertEqual(diskStore.lastCleanupMaxSizeBytes, 1024)
    }

    func test_liveDiskStore_removesExpiredImageData() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("RemoteImageDiskStoreTTLTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let store: RemoteImageDiskStore = .live(baseDirectory: baseDirectory)
        let url: URL = try makeURL()
        let cachedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)

        try store.save(Data([0x01, 0x02]), for: url, now: cachedAt)
        try store.cleanup(
            maxAge: 60,
            maxSizeBytes: 1024,
            now: cachedAt.addingTimeInterval(120)
        )

        let data: Data? = try store.data(
            for: url,
            maxAge: 60,
            now: cachedAt.addingTimeInterval(120)
        )
        XCTAssertNil(data)
    }

    func test_liveDiskStore_evictsLeastRecentlyUsedImageWhenCapacityIsExceeded() async throws {
        let baseDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("RemoteImageDiskStoreLRUTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
        let store: RemoteImageDiskStore = .live(baseDirectory: baseDirectory)
        let firstURL: URL = try XCTUnwrap(URL(string: "https://example.com/first.png"))
        let secondURL: URL = try XCTUnwrap(URL(string: "https://example.com/second.png"))
        let thirdURL: URL = try XCTUnwrap(URL(string: "https://example.com/third.png"))
        let baseDate: Date = Date(timeIntervalSince1970: 1_700_000_000)

        try store.save(Data(repeating: 0x01, count: 10), for: firstURL, now: baseDate)
        try store.save(Data(repeating: 0x02, count: 10), for: secondURL, now: baseDate.addingTimeInterval(1))
        _ = try store.data(for: firstURL, maxAge: 60 * 60, now: baseDate.addingTimeInterval(2))
        try store.save(Data(repeating: 0x03, count: 10), for: thirdURL, now: baseDate.addingTimeInterval(3))

        try store.cleanup(
            maxAge: 60 * 60,
            maxSizeBytes: 20,
            now: baseDate.addingTimeInterval(4)
        )

        let firstData: Data? = try store.data(for: firstURL, maxAge: 60 * 60, now: baseDate.addingTimeInterval(5))
        let secondData: Data? = try store.data(for: secondURL, maxAge: 60 * 60, now: baseDate.addingTimeInterval(5))
        let thirdData: Data? = try store.data(for: thirdURL, maxAge: 60 * 60, now: baseDate.addingTimeInterval(5))
        XCTAssertNotNil(firstData)
        XCTAssertNil(secondData)
        XCTAssertNotNil(thirdData)
    }
}

private extension CachedRemoteImageTests {
    func makeSUT(
        diskStore: FakeRemoteImageDiskStore,
        fetcher: RemoteImageFetchRecorder,
        maxDiskCacheAge: TimeInterval = 60 * 60 * 24 * 7,
        maxDiskCacheBytes: Int = 100 * 1024 * 1024,
        metricsRecorder: RemoteImageMetricsRecorder = .noop
    ) -> RemoteImagePipeline {
        RemoteImagePipeline(
            diskStore: diskStore.store,
            maxDiskCacheAge: maxDiskCacheAge,
            maxDiskCacheBytes: maxDiskCacheBytes,
            metricsRecorder: metricsRecorder,
            fetchData: { url in
                try await fetcher.fetch(url: url)
            }
        )
    }

    func makeURL() throws -> URL {
        try XCTUnwrap(URL(string: "https://example.com/image.png"))
    }

    func makeURL(path: String) throws -> URL {
        try XCTUnwrap(URL(string: "https://example.com/\(path)"))
    }

    func makePNGData() throws -> Data {
        let renderer: UIGraphicsImageRenderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        let image: UIImage = renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return try XCTUnwrap(image.pngData())
    }
}

private final class FakeRemoteImageDiskStore: @unchecked Sendable {
    var data: Data?
    private(set) var dataCallCount: Int = 0
    private(set) var saveCallCount: Int = 0
    private(set) var removeCallCount: Int = 0
    private(set) var cleanupCallCount: Int = 0
    private(set) var lastCleanupMaxAge: TimeInterval?
    private(set) var lastCleanupMaxSizeBytes: Int?

    init(data: Data? = nil) {
        self.data = data
    }

    var store: RemoteImageDiskStore {
        .init(
            data: { [weak self] _, _, _ in
                self?.dataCallCount += 1
                return self?.data
            },
            save: { [weak self] data, _, _ in
                self?.saveCallCount += 1
                self?.data = data
            },
            remove: { [weak self] _ in
                self?.removeCallCount += 1
                self?.data = nil
            },
            cleanupStorage: { [weak self] maxAge, maxSizeBytes, _ in
                self?.cleanupCallCount += 1
                self?.lastCleanupMaxAge = maxAge
                self?.lastCleanupMaxSizeBytes = maxSizeBytes
            }
        )
    }
}

private actor RemoteImageFetchRecorder {
    private let data: Data
    private let statusCode: Int
    private let delay: UInt64
    private let cancellationURLs: Set<URL>
    private var count: Int = 0
    private var urls: [URL] = []

    init(
        data: Data,
        statusCode: Int = 200,
        delay: UInt64 = 0,
        cancellationURLs: Set<URL> = []
    ) {
        self.data = data
        self.statusCode = statusCode
        self.delay = delay
        self.cancellationURLs = cancellationURLs
    }

    func fetch(url: URL) async throws -> (Data, URLResponse) {
        count += 1
        urls.append(url)
        if cancellationURLs.contains(url) {
            throw CancellationError()
        }
        if delay > 0 {
            try await Task.sleep(nanoseconds: delay)
        }
        let response: HTTPURLResponse = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (data, response)
    }

    func requestCount() -> Int {
        count
    }

    func requestedURLs() -> [URL] {
        urls
    }
}

private final class RemoteImageMetricsRecorderSpy: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private var recordedEvents: [RemoteImageMetricEvent] = []

    var recorder: RemoteImageMetricsRecorder {
        .init { [weak self] event in
            self?.record(event)
        }
    }

    func record(_ event: RemoteImageMetricEvent) {
        lock.lock()
        defer { lock.unlock() }
        recordedEvents.append(event)
    }

    func events() -> [RemoteImageMetricEvent] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }
}
