//
//  Project.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription
@preconcurrency import ProjectDescriptionHelpers

let project: Project = Project(
    name: "Data",
    organizationName: Environment.organizationName,
    options: .options(
        defaultKnownRegions: ["en", "ko"],
        developmentRegion: "ko"
    ),
    settings: Configuration.defaultSettings(),
    targets: [
        Target.staticLibraryTarget(
            name: "Data",
            resource: false,
            dependencies: DependencyInformation.dependencies(of: "Data")
        ),
        Target.target(
            name: "DataTests",
            destinations: .iOS,
            product: .unitTests,
            bundleId: "\(Environment.organizationName).\(Environment.appName).DataTests",
            deploymentTargets: Environment.deploymentTarget,
            infoPlist: .default,
            sources: ["Tests/**"],
            resources: [],
            scripts: [.swiftLint],
            dependencies: [.target(name: "Data")] + DependencyInformation.dependencies(of: "Data")
        )
    ],
    schemes: [
        Scheme.scheme(
            name: "Data",
            buildAction: .buildAction(targets: [.target("Data")]),
            testAction: .targets(
                [.testableTarget(target: .target("DataTests"), parallelization: .disabled)],
                configuration: .debug,
                expandVariableFromTarget: .target("Data"),
                options: .options(coverage: true, codeCoverageTargets: [.target("Data")])
            ),
            runAction: .runAction(configuration: .debug),
            archiveAction: .archiveAction(configuration: .release),
            profileAction: .profileAction(configuration: .release),
            analyzeAction: .analyzeAction(configuration: .debug)
        ),
        Scheme.scheme(
            name: "DataDebug",
            buildAction: .buildAction(targets: [.target("Data")]),
            testAction: .targets(
                [.testableTarget(target: .target("DataTests"), parallelization: .disabled)],
                configuration: .debug,
                expandVariableFromTarget: .target("Data"),
                options: .options(coverage: true, codeCoverageTargets: [.target("Data")])
            ),
            runAction: .runAction(configuration: .debug),
            archiveAction: .archiveAction(configuration: .debug),
            profileAction: .profileAction(configuration: .debug),
            analyzeAction: .analyzeAction(configuration: .debug)
        ),
        Scheme.scheme(
            name: "DataRelease",
            buildAction: .buildAction(targets: [.target("Data")]),
            testAction: .targets(
                [.testableTarget(target: .target("DataTests"), parallelization: .disabled)],
                configuration: .release,
                expandVariableFromTarget: .target("Data"),
                options: .options(coverage: true, codeCoverageTargets: [.target("Data")])
            ),
            runAction: .runAction(configuration: .release),
            archiveAction: .archiveAction(configuration: .release),
            profileAction: .profileAction(configuration: .release),
            analyzeAction: .analyzeAction(configuration: .release)
        )
    ]
)
