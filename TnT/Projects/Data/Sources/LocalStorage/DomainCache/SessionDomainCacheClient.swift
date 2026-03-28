//
//  SessionDomainCacheClient.swift
//  Data
//
//  Created by 박민서 on 3/28/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation

struct SessionCacheWritePermit: Equatable, Sendable {
    let namespace: String
    let generation: UInt64
}

enum SessionCacheInvalidationScope: Hashable, Sendable {
    case all
    case user
    case trainer
    case trainee
}

struct SessionCacheClearToken: Equatable, Sendable {
    let namespace: String
    let generation: UInt64
    let scope: SessionCacheInvalidationScope
}

actor SessionCacheWriteGuard {
    static let live: SessionCacheWriteGuard = .init()

    private struct NamespaceState {
        var generation: UInt64 = 0
        var isBlocked: Bool = false
        var failedScopes: Set<SessionCacheInvalidationScope> = []
        var activeClearGeneration: UInt64?
        var clearWaiters: [ClearWaiter] = []
        var inFlightWriteCounts: [UInt64: Int] = [:]
        var writeDrainWaiters: [WriteDrainWaiter] = []
    }

    private struct ClearWaiter {
        let scope: SessionCacheInvalidationScope
        let continuation: CheckedContinuation<SessionCacheClearToken, Never>
    }

    private struct WriteDrainWaiter {
        let clearGeneration: UInt64
        let continuation: CheckedContinuation<Void, Never>
    }

    private var namespaceStates: [String: NamespaceState] = [:]

    func makePermit(namespace: String) -> SessionCacheWritePermit? {
        let state: NamespaceState = namespaceStates[namespace, default: .init()]
        guard !state.isBlocked else { return nil }
        return .init(namespace: namespace, generation: state.generation)
    }

    func isValid(_ permit: SessionCacheWritePermit) -> Bool {
        let state: NamespaceState = namespaceStates[permit.namespace, default: .init()]
        return !state.isBlocked && state.generation == permit.generation
    }

    func beginWrite(_ permit: SessionCacheWritePermit) -> Bool {
        var state: NamespaceState = namespaceStates[permit.namespace, default: .init()]
        guard !state.isBlocked, state.generation == permit.generation else { return false }

        state.inFlightWriteCounts[permit.generation, default: 0] += 1
        namespaceStates[permit.namespace] = state
        return true
    }

    func endWrite(_ permit: SessionCacheWritePermit) {
        var state: NamespaceState = namespaceStates[permit.namespace, default: .init()]
        let remainingCount: Int = max(
            state.inFlightWriteCounts[permit.generation, default: 0] - 1,
            0
        )

        if remainingCount == 0 {
            state.inFlightWriteCounts[permit.generation] = nil
        } else {
            state.inFlightWriteCounts[permit.generation] = remainingCount
        }

        let readyWaiters: [WriteDrainWaiter] = state.writeDrainWaiters.filter {
            hasNoWrites(before: $0.clearGeneration, in: state)
        }
        state.writeDrainWaiters.removeAll { waiter in
            readyWaiters.contains { $0.clearGeneration == waiter.clearGeneration }
        }
        namespaceStates[permit.namespace] = state
        readyWaiters.forEach { $0.continuation.resume() }
    }

    func beginClear(
        namespace: String,
        scope: SessionCacheInvalidationScope
    ) async -> SessionCacheClearToken {
        var state: NamespaceState = namespaceStates[namespace, default: .init()]

        if state.activeClearGeneration != nil {
            return await withCheckedContinuation { continuation in
                var currentState: NamespaceState = namespaceStates[namespace, default: .init()]
                currentState.clearWaiters.append(
                    .init(
                        scope: scope,
                        continuation: continuation
                    )
                )
                namespaceStates[namespace] = currentState
            }
        }

        state.generation &+= 1
        state.isBlocked = true
        state.activeClearGeneration = state.generation
        namespaceStates[namespace] = state
        return .init(
            namespace: namespace,
            generation: state.generation,
            scope: scope
        )
    }

    func waitForWrites(before token: SessionCacheClearToken) async {
        let state: NamespaceState = namespaceStates[token.namespace, default: .init()]
        guard !hasNoWrites(before: token.generation, in: state) else { return }

        await withCheckedContinuation { continuation in
            var currentState: NamespaceState = namespaceStates[token.namespace, default: .init()]
            currentState.writeDrainWaiters.append(
                .init(clearGeneration: token.generation, continuation: continuation)
            )
            namespaceStates[token.namespace] = currentState
        }
    }

    func finishClear(_ token: SessionCacheClearToken, succeeded: Bool) {
        var state: NamespaceState = namespaceStates[token.namespace, default: .init()]
        guard state.activeClearGeneration == token.generation else { return }

        if succeeded {
            switch token.scope {
            case .all:
                state.failedScopes.removeAll()
            case .user, .trainer, .trainee:
                state.failedScopes.remove(token.scope)
            }
        } else {
            state.failedScopes.insert(token.scope)
        }

        if !state.clearWaiters.isEmpty {
            let nextClear: ClearWaiter = state.clearWaiters.removeFirst()
            state.generation &+= 1
            state.activeClearGeneration = state.generation
            state.isBlocked = true
            let nextToken: SessionCacheClearToken = .init(
                namespace: token.namespace,
                generation: state.generation,
                scope: nextClear.scope
            )
            namespaceStates[token.namespace] = state
            nextClear.continuation.resume(returning: nextToken)
            return
        }

        state.activeClearGeneration = nil
        state.isBlocked = !state.failedScopes.isEmpty
        namespaceStates[token.namespace] = state
    }

    private func hasNoWrites(before generation: UInt64, in state: NamespaceState) -> Bool {
        !state.inFlightWriteCounts.contains { writeGeneration, count in
            writeGeneration < generation && count > 0
        }
    }
}

struct SessionDomainCacheClient: Sendable {
    private let clearHandler: @Sendable (String) async throws -> Void
    private let maintenanceHandler: @Sendable () async throws -> Void
    private let writeGuard: SessionCacheWriteGuard

    init(
        clearUser: @escaping @Sendable (String) async throws -> Void,
        clearTrainer: @escaping @Sendable (String) async throws -> Void,
        clearTrainee: @escaping @Sendable (String) async throws -> Void,
        maintainUser: @escaping @Sendable () async throws -> Void = {},
        maintainTrainer: @escaping @Sendable () async throws -> Void = {},
        maintainTrainee: @escaping @Sendable () async throws -> Void = {},
        writeGuard: SessionCacheWriteGuard = .init()
    ) {
        self.writeGuard = writeGuard
        self.clearHandler = { namespace in
            try await Self.attemptAll([
                { try await clearUser(namespace) },
                { try await clearTrainer(namespace) },
                { try await clearTrainee(namespace) }
            ])
        }
        self.maintenanceHandler = {
            try await Self.attemptAll([
                maintainUser,
                maintainTrainer,
                maintainTrainee
            ])
        }
    }

    func clear(namespace: String) async throws {
        try await performClear(
            namespace: namespace,
            scope: .all
        ) {
            try await clearHandler(namespace)
        }
    }

    func clear(
        namespace: String,
        scope: SessionCacheInvalidationScope,
        operation: @Sendable () async throws -> Void
    ) async throws {
        try await performClear(
            namespace: namespace,
            scope: scope,
            operation: operation
        )
    }

    private func performClear(
        namespace: String,
        scope: SessionCacheInvalidationScope,
        operation: @Sendable () async throws -> Void
    ) async throws {
        let token: SessionCacheClearToken = await writeGuard.beginClear(
            namespace: namespace,
            scope: scope
        )
        await writeGuard.waitForWrites(before: token)

        do {
            try await operation()
            await writeGuard.finishClear(token, succeeded: true)
        } catch {
            await writeGuard.finishClear(token, succeeded: false)
            throw error
        }
    }

    func makeWritePermit(namespace: String) async -> SessionCacheWritePermit? {
        await writeGuard.makePermit(namespace: namespace)
    }

    func makeWritePermit(namespace: String?) async -> SessionCacheWritePermit? {
        guard let namespace else { return nil }
        return await writeGuard.makePermit(namespace: namespace)
    }

    func isWritePermitted(_ permit: SessionCacheWritePermit) async -> Bool {
        await writeGuard.isValid(permit)
    }

    func withWritePermit(
        _ permit: SessionCacheWritePermit,
        operation: @Sendable () async throws -> Void
    ) async throws -> Bool {
        guard await writeGuard.beginWrite(permit) else { return false }

        do {
            try await operation()
            await writeGuard.endWrite(permit)
            return true
        } catch {
            await writeGuard.endWrite(permit)
            throw error
        }
    }

    func loadIfAccessible<Value: Sendable>(
        namespace: String,
        operation: @Sendable () async throws -> Value?
    ) async throws -> Value? {
        guard let permit: SessionCacheWritePermit = await writeGuard.makePermit(namespace: namespace) else {
            return nil
        }

        let value: Value? = try await operation()
        guard await writeGuard.isValid(permit) else { return nil }
        return value
    }

    func performMaintenance() async throws {
        try await maintenanceHandler()
    }

    private static func attemptAll(
        _ actions: [@Sendable () async throws -> Void]
    ) async throws {
        var firstError: Error?

        for action in actions {
            do {
                try await action()
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }

        if let firstError {
            throw firstError
        }
    }
}

extension SessionDomainCacheClient {
    static let live: SessionDomainCacheClient = .init(
        clearUser: { try await UserDomainCacheStore.live.clear(namespace: $0) },
        clearTrainer: { try await TrainerDomainCacheStore.live.clear(namespace: $0) },
        clearTrainee: { try await TraineeDomainCacheStore.live.clear(namespace: $0) },
        maintainUser: { try await UserDomainCacheStore.live.performMaintenance() },
        maintainTrainer: { try await TrainerDomainCacheStore.live.performMaintenance() },
        maintainTrainee: { try await TraineeDomainCacheStore.live.performMaintenance() },
        writeGuard: .live
    )

    static var noop: SessionDomainCacheClient {
        .init(
            clearUser: { _ in },
            clearTrainer: { _ in },
            clearTrainee: { _ in }
        )
    }
}
