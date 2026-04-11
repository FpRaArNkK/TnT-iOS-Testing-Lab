//
//  Project.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription
@preconcurrency import ProjectDescriptionHelpers

let project: Project = Project.staticLibraryProejct(
    name: "Data",
    resource: false,
    includeTests: true,
    testDependencies: DependencyInformation.dependencies(of: "Data"),
    productTestExclusions: ["Tests/LocalStorage/DomainCache/DomainCacheBackendBenchmarkTests.swift"],
    separatedTestTargetName: "DataPerformanceTests",
    separatedTestSources: ["Tests/LocalStorage/DomainCache/DomainCacheBackendBenchmarkTests.swift"]
)
