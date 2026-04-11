//
//  Project.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription
@preconcurrency import ProjectDescriptionHelpers

let project = Project.staticLibraryProejct(
    name: "Presentation",
    resource: false,
    includeTests: true,
    testDependencies: DependencyInformation.dependencies(of: "Presentation"),
    productTestExclusions: ["Tests/Performance/**"],
    separatedTestTargetName: "PresentationPerformanceTests",
    separatedTestSources: ["Tests/Performance/**"]
)
