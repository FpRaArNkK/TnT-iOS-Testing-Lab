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
}

private extension CachedRemoteImageTests {
    func makeSUT(
        diskStore: FakeRemoteImageDiskStore,
        fetcher: RemoteImageFetchRecorder
    ) -> RemoteImagePipeline {
        RemoteImagePipeline(
            diskStore: diskStore.store,
            fetchData: { url in
                try await fetcher.fetch(url: url)
            }
        )
    }

    func makeURL() throws -> URL {
        try XCTUnwrap(URL(string: "https://example.com/image.png"))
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

private final class FakeRemoteImageDiskStore {
    var data: Data?
    private(set) var dataCallCount: Int = 0
    private(set) var saveCallCount: Int = 0
    private(set) var removeCallCount: Int = 0
    private(set) var removeExpiredCallCount: Int = 0

    init(data: Data? = nil) {
        self.data = data
    }

    var store: RemoteImageDiskStore {
        .init(
            data: { [weak self] _, _, _ in
                self?.dataCallCount += 1
                return self?.data
            },
            save: { [weak self] data, _ in
                self?.saveCallCount += 1
                self?.data = data
            },
            remove: { [weak self] _ in
                self?.removeCallCount += 1
                self?.data = nil
            },
            removeExpired: { [weak self] _, _ in
                self?.removeExpiredCallCount += 1
            }
        )
    }
}

private actor RemoteImageFetchRecorder {
    private let data: Data
    private let statusCode: Int
    private let delay: UInt64
    private var count: Int = 0

    init(
        data: Data,
        statusCode: Int = 200,
        delay: UInt64 = 0
    ) {
        self.data = data
        self.statusCode = statusCode
        self.delay = delay
    }

    func fetch(url: URL) async throws -> (Data, URLResponse) {
        count += 1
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
}
