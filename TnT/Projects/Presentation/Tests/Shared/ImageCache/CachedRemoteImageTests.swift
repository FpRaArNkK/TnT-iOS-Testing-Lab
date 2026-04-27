//
//  CachedRemoteImageTests.swift
//  PresentationTests
//
//  Created by 박민서 on 2/24/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import SwiftUI
import UIKit
import XCTest
@testable import Presentation

final class CachedRemoteImageTests: XCTestCase {
    func test_transportRequest_ignoresSharedURLCache() throws {
        let configuration: URLSessionConfiguration = RemoteImageTransport.configuration()
        let request: URLRequest = RemoteImageTransport.request(for: try makeURL())

        XCTAssertNil(configuration.urlCache)
        XCTAssertEqual(configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
    }

    func test_loadState_ignoresLateCompletionFromPreviousURLRequest() {
        var sut: CachedRemoteImageLoadState = .init()
        let previousRequestID: UUID = sut.beginRequest()
        let currentRequestID: UUID = sut.beginRequest()

        XCTAssertTrue(sut.complete(.success(Image(systemName: "checkmark")), requestID: currentRequestID))
        XCTAssertFalse(sut.complete(.failure(TestError()), requestID: previousRequestID))
        XCTAssertEqual(sut.currentRequestID, currentRequestID)
    }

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

    func test_image_recordsMeasurementResourceIdentityOnCacheOutcomes() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let metricsRecorder: RemoteImageMetricsRecorderSpy = RemoteImageMetricsRecorderSpy()
        let sut: RemoteImagePipeline = makeSUT(
            diskStore: diskStore,
            fetcher: fetcher,
            metricsRecorder: metricsRecorder.recorder
        )
        let url: URL = try makeURL()

        _ = try await sut.image(for: url, measurementResourceID: "diet-record-101")
        _ = try await sut.image(for: url, measurementResourceID: "diet-record-101")

        let events: [RemoteImageMetricEvent] = metricsRecorder.events()
        XCTAssertEqual(
            events.map { $0.attributes["measurement.resource_id"] },
            ["diet-record-101", "diet-record-101", "diet-record-101"]
        )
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

    func test_purgeUserData_clearsMemoryAndDiskBeforeSameURLIsRequestedByNextUser() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, fetcher: fetcher)
        let url: URL = try makeURL()

        _ = try await sut.image(for: url)
        _ = try await sut.image(for: url)
        try await sut.purgeUserData()
        _ = try await sut.image(for: url)

        XCTAssertEqual(diskStore.removeAllCallCount, 1)
        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 2)
    }

    func test_purgeUserData_preventsCancelledRequestFromRepopulatingCacheWhenFetcherFinishesLate() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: ControlledRemoteImageFetcher = ControlledRemoteImageFetcher(data: try makePNGData())
        let sut: RemoteImagePipeline = makeSUT(diskStore: diskStore, controlledFetcher: fetcher)
        let url: URL = try makeURL()

        let previousUserRequest: Task<UIImage, Error> = Task {
            try await sut.image(for: url)
        }
        await fetcher.waitUntilRequestCount(1)

        try await sut.purgeUserData()
        await fetcher.completeRequest(at: 0)

        do {
            _ = try await previousUserRequest.value
            XCTFail("Expected the previous user's request to be discarded")
        } catch is CancellationError {
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        XCTAssertEqual(diskStore.saveCallCount, 0)
        XCTAssertNil(diskStore.data)

        let currentUserRequest: Task<UIImage, Error> = Task {
            try await sut.image(for: url)
        }
        await fetcher.waitUntilRequestCount(2)
        await fetcher.completeRequest(at: 1)
        _ = try await currentUserRequest.value
        _ = try await sut.image(for: url)

        XCTAssertEqual(diskStore.saveCallCount, 1)
        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 2)
    }

    func test_image_whenCacheReadIsBypassed_fetchesEveryTimeButStillWritesCache() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore(data: try makePNGData())
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let metricsRecorder: RemoteImageMetricsRecorderSpy = RemoteImageMetricsRecorderSpy()
        let sut: RemoteImagePipeline = makeSUT(
            diskStore: diskStore,
            fetcher: fetcher,
            metricsRecorder: metricsRecorder.recorder,
            shouldBypassCacheRead: { true }
        )
        let url: URL = try makeURL()

        _ = try await sut.image(for: url)
        _ = try await sut.image(for: url)

        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 2)
        XCTAssertEqual(diskStore.dataCallCount, 0)
        XCTAssertEqual(diskStore.saveCallCount, 2)
        XCTAssertEqual(
            metricsRecorder.events().filter { $0.name == "image.cache.bypass" }.count,
            2
        )
    }

    #if TNT_PERFORMANCE_VARIANTS
    func test_resetForPerformanceMeasurement_clearsMemoryDiskAndURLCache() async throws {
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore()
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let urlCache: RemoteImageURLCacheSpy = RemoteImageURLCacheSpy()
        let sut: RemoteImagePipeline = makeMeasurementSUT(
            diskStore: diskStore,
            fetcher: fetcher,
            urlCache: urlCache
        )
        let url: URL = try makeURL()

        _ = try await sut.image(for: url)
        try await sut.resetForPerformanceMeasurement()
        _ = try await sut.image(for: url)

        XCTAssertEqual(diskStore.removeAllCallCount, 1)
        XCTAssertEqual(urlCache.removedURLs, [url])
        XCTAssertEqual(urlCache.removeAllCallCount, 1)
        let requestCount: Int = await fetcher.requestCount()
        XCTAssertEqual(requestCount, 2)
    }

    func test_resetForPerformanceMeasurement_propagatesDiskRemovalFailureWithoutSuccessMetric() async throws {
        let expectedError: FakeRemoteImageDiskStore.Error = .removeAllFailed
        let diskStore: FakeRemoteImageDiskStore = FakeRemoteImageDiskStore(removeAllError: expectedError)
        let fetcher: RemoteImageFetchRecorder = RemoteImageFetchRecorder(data: try makePNGData())
        let urlCache: RemoteImageURLCacheSpy = RemoteImageURLCacheSpy()
        let metricsRecorder: RemoteImageMetricsRecorderSpy = RemoteImageMetricsRecorderSpy()
        let sut: RemoteImagePipeline = makeMeasurementSUT(
            diskStore: diskStore,
            fetcher: fetcher,
            urlCache: urlCache,
            metricsRecorder: metricsRecorder.recorder
        )

        do {
            try await sut.resetForPerformanceMeasurement()
            XCTFail("Expected disk removal failure")
        } catch let error as FakeRemoteImageDiskStore.Error {
            XCTAssertEqual(error, expectedError)
        } catch {
            XCTFail("Expected FakeRemoteImageDiskStore.Error, got \(error)")
        }

        XCTAssertEqual(diskStore.removeAllCallCount, 1)
        XCTAssertEqual(urlCache.removeAllCallCount, 0)
        XCTAssertFalse(metricsRecorder.events().contains { $0.name == "image.cache.reset" })
    }
    #endif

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
        metricsRecorder: RemoteImageMetricsRecorder = .noop,
        shouldBypassCacheRead: @escaping @Sendable () -> Bool = { false }
    ) -> RemoteImagePipeline {
        RemoteImagePipeline(
            diskStore: diskStore.store,
            maxDiskCacheAge: maxDiskCacheAge,
            maxDiskCacheBytes: maxDiskCacheBytes,
            metricsRecorder: metricsRecorder,
            fetchData: { url in
                try await fetcher.fetch(url: url)
            },
            shouldBypassCacheRead: shouldBypassCacheRead
        )
    }

    func makeSUT(
        diskStore: FakeRemoteImageDiskStore,
        controlledFetcher: ControlledRemoteImageFetcher
    ) -> RemoteImagePipeline {
        RemoteImagePipeline(
            diskStore: diskStore.store,
            fetchData: { url in
                await controlledFetcher.fetch(url: url)
            }
        )
    }

    #if TNT_PERFORMANCE_VARIANTS
    func makeMeasurementSUT(
        diskStore: FakeRemoteImageDiskStore,
        fetcher: RemoteImageFetchRecorder,
        urlCache: URLCache,
        metricsRecorder: RemoteImageMetricsRecorder = .noop
    ) -> RemoteImagePipeline {
        RemoteImagePipeline(
            diskStore: diskStore.store,
            metricsRecorder: metricsRecorder,
            measurementURLCache: urlCache,
            fetchData: { url in
                try await fetcher.fetch(url: url)
            }
        )
    }
    #endif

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

private struct TestError: Error {}

#if TNT_PERFORMANCE_VARIANTS
private final class RemoteImageURLCacheSpy: URLCache, @unchecked Sendable {
    private(set) var removedURLs: [URL] = []
    private(set) var removeAllCallCount: Int = 0

    override init() {
        super.init(memoryCapacity: 0, diskCapacity: 0, diskPath: nil)
    }

    override func removeCachedResponse(for request: URLRequest) {
        if let url: URL = request.url {
            removedURLs.append(url)
        }
    }

    override func removeAllCachedResponses() {
        removeAllCallCount += 1
    }
}
#endif

private final class FakeRemoteImageDiskStore: @unchecked Sendable {
    enum Error: Swift.Error, Equatable {
        case removeAllFailed
    }

    var data: Data?
    private let removeAllError: Error?
    private(set) var dataCallCount: Int = 0
    private(set) var saveCallCount: Int = 0
    private(set) var removeCallCount: Int = 0
    private(set) var cleanupCallCount: Int = 0
    private(set) var removeAllCallCount: Int = 0
    private(set) var lastCleanupMaxAge: TimeInterval?
    private(set) var lastCleanupMaxSizeBytes: Int?

    init(data: Data? = nil, removeAllError: Error? = nil) {
        self.data = data
        self.removeAllError = removeAllError
    }

    var store: RemoteImageDiskStore {
        let data: (URL, TimeInterval, Date) throws -> Data? = { [weak self] _, _, _ in
            self?.dataCallCount += 1
            return self?.data
        }
        let save: (Data, URL, Date) throws -> Void = { [weak self] data, _, _ in
            self?.saveCallCount += 1
            self?.data = data
        }
        let remove: (URL) throws -> Void = { [weak self] _ in
            self?.removeCallCount += 1
            self?.data = nil
        }
        let cleanupStorage: (TimeInterval, Int, Date) throws -> Void = { [weak self] maxAge, maxSizeBytes, _ in
            self?.cleanupCallCount += 1
            self?.lastCleanupMaxAge = maxAge
            self?.lastCleanupMaxSizeBytes = maxSizeBytes
        }

        return .init(
            data: data,
            save: save,
            remove: remove,
            cleanupStorage: cleanupStorage,
            removeAllStorage: { [weak self] in
                self?.removeAllCallCount += 1
                if let error: Error = self?.removeAllError {
                    throw error
                }
                self?.data = nil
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

private actor ControlledRemoteImageFetcher {
    private struct PendingRequest {
        let url: URL
        let continuation: CheckedContinuation<(Data, URLResponse), Never>
    }

    private let data: Data
    private var pendingRequests: [PendingRequest] = []
    private var requestCountContinuations: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(data: Data) {
        self.data = data
    }

    func fetch(url: URL) async -> (Data, URLResponse) {
        await withCheckedContinuation { continuation in
            pendingRequests.append(.init(url: url, continuation: continuation))
            resumeRequestCountContinuations()
        }
    }

    func waitUntilRequestCount(_ expectedCount: Int) async {
        guard pendingRequests.count < expectedCount else { return }
        await withCheckedContinuation { continuation in
            requestCountContinuations.append((expectedCount, continuation))
        }
    }

    func completeRequest(at index: Int) {
        let request: PendingRequest = pendingRequests[index]
        let response: HTTPURLResponse = HTTPURLResponse(
            url: request.url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        request.continuation.resume(returning: (data, response))
    }

    func requestCount() -> Int {
        pendingRequests.count
    }

    private func resumeRequestCountContinuations() {
        let readyContinuations = requestCountContinuations.filter { pendingRequests.count >= $0.count }
        requestCountContinuations.removeAll { pendingRequests.count >= $0.count }
        readyContinuations.forEach { $0.continuation.resume() }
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
