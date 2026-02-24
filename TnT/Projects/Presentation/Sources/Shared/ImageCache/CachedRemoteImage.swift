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
            withTransaction(transaction) {
                phase = .success(Image(uiImage: uiImage))
            }
        } catch is CancellationError {
            return
        } catch {
            withTransaction(transaction) {
                phase = .failure(error)
            }
        }
    }
}

actor RemoteImagePipeline {
    static let shared: RemoteImagePipeline = .init()

    private let memoryCache: NSCache<NSURL, UIImage>
    private let diskStore: RemoteImageDiskStore
    private let maxDiskCacheAge: TimeInterval
    private let now: @Sendable () -> Date
    private let fetchData: @Sendable (URL) async throws -> (Data, URLResponse)
    private var inFlightTasks: [URL: Task<UIImage, Error>] = [:]

    init(
        memoryCache: NSCache<NSURL, UIImage> = NSCache<NSURL, UIImage>(),
        diskStore: RemoteImageDiskStore = .live,
        maxDiskCacheAge: TimeInterval = 60 * 60 * 24 * 7,
        now: @escaping @Sendable () -> Date = { Date() },
        fetchData: @escaping @Sendable (URL) async throws -> (Data, URLResponse) = { url in
            try await URLSession.shared.data(from: url)
        }
    ) {
        memoryCache.countLimit = 100
        self.memoryCache = memoryCache
        self.diskStore = diskStore
        self.maxDiskCacheAge = maxDiskCacheAge
        self.now = now
        self.fetchData = fetchData
    }

    func image(for url: URL) async throws -> UIImage {
        if let cachedImage: UIImage = memoryCache.object(forKey: url as NSURL) {
            return cachedImage
        }

        if let task: Task<UIImage, Error> = inFlightTasks[url] {
            return try await task.value
        }

        let task: Task<UIImage, Error> = Task {
            try await loadImage(for: url)
        }
        inFlightTasks[url] = task
        defer { inFlightTasks[url] = nil }

        return try await task.value
    }
}

private extension RemoteImagePipeline {
    func loadImage(for url: URL) async throws -> UIImage {
        if let data: Data = try? diskStore.data(
            for: url,
            maxAge: maxDiskCacheAge,
            now: now()
        ) {
            if let image: UIImage = UIImage(data: data) {
                memoryCache.setObject(image, forKey: url as NSURL)
                return image
            }
            try? diskStore.removeData(for: url)
        }

        let (data, response): (Data, URLResponse) = try await fetchData(url)
        if let httpResponse: HTTPURLResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        guard let image: UIImage = UIImage(data: data) else {
            try? diskStore.removeData(for: url)
            throw URLError(.cannotDecodeContentData)
        }

        try? diskStore.save(data, for: url)
        try? diskStore.removeExpiredData(maxAge: maxDiskCacheAge, now: now())
        memoryCache.setObject(image, forKey: url as NSURL)
        return image
    }
}

struct RemoteImageDiskStore {
    let data: (URL, TimeInterval, Date) throws -> Data?
    let save: (Data, URL) throws -> Void
    let remove: (URL) throws -> Void
    let removeExpired: (TimeInterval, Date) throws -> Void

    func data(for url: URL, maxAge: TimeInterval, now: Date) throws -> Data? {
        try data(url, maxAge, now)
    }

    func save(_ data: Data, for url: URL) throws {
        try save(data, url)
    }

    func removeData(for url: URL) throws {
        try remove(url)
    }

    func removeExpiredData(maxAge: TimeInterval, now: Date) throws {
        try removeExpired(maxAge, now)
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

        return .init(
            data: { url, maxAge, now in
                let fileURL: URL = fileURL(for: url)
                guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
                guard !isExpired(fileURL, maxAge: maxAge, now: now) else {
                    try? fileManager.removeItem(at: fileURL)
                    return nil
                }
                return try Data(contentsOf: fileURL)
            },
            save: { data, url in
                try fileManager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true
                )
                try data.write(to: fileURL(for: url), options: .atomic)
            },
            remove: { url in
                let fileURL: URL = fileURL(for: url)
                guard fileManager.fileExists(atPath: fileURL.path) else { return }
                try fileManager.removeItem(at: fileURL)
            },
            removeExpired: { maxAge, now in
                guard fileManager.fileExists(atPath: directory.path) else { return }
                let fileURLs: [URL] = try fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.contentModificationDateKey]
                )
                for fileURL in fileURLs where isExpired(fileURL, maxAge: maxAge, now: now) {
                    try? fileManager.removeItem(at: fileURL)
                }
            }
        )
    }
}
