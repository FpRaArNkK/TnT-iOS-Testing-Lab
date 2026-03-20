//
//  DomainCacheContainer.swift
//  Data
//
//  Created by 박민서 on 3/20/26.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import CoreData
import Foundation

final class DomainCacheContainer: @unchecked Sendable {
    let persistentContainer: NSPersistentContainer

    init(storeURL: URL? = nil) throws {
        let model: NSManagedObjectModel = Self.makeModel()
        persistentContainer = NSPersistentContainer(name: "DomainCache", managedObjectModel: model)

        let description: NSPersistentStoreDescription
        if let storeURL {
            try FileManager.default.createDirectory(
                at: storeURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            description = NSPersistentStoreDescription(url: storeURL)
            description.type = NSSQLiteStoreType
        } else {
            description = NSPersistentStoreDescription()
            description.type = NSInMemoryStoreType
        }
        description.shouldAddStoreAsynchronously = false
        persistentContainer.persistentStoreDescriptions = [description]

        var loadError: Error?
        persistentContainer.loadPersistentStores { _, error in
            loadError = error
        }
        if let loadError {
            throw loadError
        }

        persistentContainer.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    static func inMemory() throws -> DomainCacheContainer {
        try DomainCacheContainer()
    }

    static func diskBacked(storeURL: URL) throws -> DomainCacheContainer {
        try DomainCacheContainer(storeURL: storeURL)
    }
}

extension DomainCacheContainer {
    enum Record {
        static let entityName: String = "DomainCacheRecord"
        static let key: String = "key"
        static let namespace: String = "namespace"
        static let policyDirectoryName: String = "policyDirectoryName"
        static let savedAt: String = "savedAt"
        static let snapshotData: String = "snapshotData"
    }

    func newBackgroundContext() -> NSManagedObjectContext {
        let context: NSManagedObjectContext = persistentContainer.newBackgroundContext()
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        return context
    }

    func closePersistentStores() throws {
        let coordinator: NSPersistentStoreCoordinator = persistentContainer.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try coordinator.remove(store)
        }
    }
}

private extension DomainCacheContainer {
    static func makeModel() -> NSManagedObjectModel {
        let entity: NSEntityDescription = NSEntityDescription()
        entity.name = Record.entityName
        entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)

        let key: NSAttributeDescription = stringAttribute(named: Record.key)
        let namespace: NSAttributeDescription = stringAttribute(named: Record.namespace)
        let policyDirectoryName: NSAttributeDescription = stringAttribute(named: Record.policyDirectoryName)
        let savedAt: NSAttributeDescription = dateAttribute(named: Record.savedAt)
        let snapshotData: NSAttributeDescription = binaryDataAttribute(named: Record.snapshotData)

        entity.properties = [key, namespace, policyDirectoryName, savedAt, snapshotData]
        entity.uniquenessConstraints = [[Record.key, Record.namespace, Record.policyDirectoryName]]

        let model: NSManagedObjectModel = NSManagedObjectModel()
        model.entities = [entity]
        return model
    }

    static func stringAttribute(named name: String) -> NSAttributeDescription {
        let attribute: NSAttributeDescription = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = .stringAttributeType
        attribute.isOptional = false
        return attribute
    }

    static func dateAttribute(named name: String) -> NSAttributeDescription {
        let attribute: NSAttributeDescription = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = .dateAttributeType
        attribute.isOptional = false
        return attribute
    }

    static func binaryDataAttribute(named name: String) -> NSAttributeDescription {
        let attribute: NSAttributeDescription = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = .binaryDataAttributeType
        attribute.isOptional = false
        attribute.allowsExternalBinaryDataStorage = true
        return attribute
    }
}
