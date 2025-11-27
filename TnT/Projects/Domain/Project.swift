//
//  Project.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription
@preconcurrency import ProjectDescriptionHelpers

let project: Project = Project(
    name: "Domain",
    organizationName: Environment.organizationName,
    options: .options(
        defaultKnownRegions: ["en", "ko"],
        developmentRegion: "ko"
    ),
    settings: Configuration.defaultSettings(),
    targets: [
        Target.staticLibraryTarget(
            name: "Domain",
            resource: false,
            dependencies: DependencyInformation.dependencies(of: "Domain")
        ),
        Target.target(
            name: "DomainTests",
            destinations: .iOS,
            product: .unitTests,
            bundleId: "\(Environment.organizationName).\(Environment.appName).DomainTests",
            deploymentTargets: Environment.deploymentTarget,
            infoPlist: .default,
            sources: ["Tests/**"],
            resources: [],
            scripts: [.swiftLint],
            dependencies: [.target(name: "Domain")]
        )
    ],
    schemes: [
        Scheme.scheme(
            name: "Domain",
            buildAction: .buildAction(targets: [.target("Domain")]),
            testAction: .targets(
                [.testableTarget(target: .target("DomainTests"), parallelization: .disabled)],
                configuration: .debug,
                expandVariableFromTarget: .target("Domain"),
                options: .options(coverage: true, codeCoverageTargets: [.target("Domain")])
            ),
            runAction: .runAction(configuration: .debug),
            archiveAction: .archiveAction(configuration: .release),
            profileAction: .profileAction(configuration: .release),
            analyzeAction: .analyzeAction(configuration: .debug)
        ),
        Scheme.scheme(
            name: "DomainDebug",
            buildAction: .buildAction(targets: [.target("Domain")]),
            testAction: .targets(
                [.testableTarget(target: .target("DomainTests"), parallelization: .disabled)],
                configuration: .debug,
                expandVariableFromTarget: .target("Domain"),
                options: .options(coverage: true, codeCoverageTargets: [.target("Domain")])
            ),
            runAction: .runAction(configuration: .debug),
            archiveAction: .archiveAction(configuration: .debug),
            profileAction: .profileAction(configuration: .debug),
            analyzeAction: .analyzeAction(configuration: .debug)
        ),
        Scheme.scheme(
            name: "DomainRelease",
            buildAction: .buildAction(targets: [.target("Domain")]),
            testAction: .targets(
                [.testableTarget(target: .target("DomainTests"), parallelization: .disabled)],
                configuration: .release,
                expandVariableFromTarget: .target("Domain"),
                options: .options(coverage: true, codeCoverageTargets: [.target("Domain")])
            ),
            runAction: .runAction(configuration: .release),
            archiveAction: .archiveAction(configuration: .release),
            profileAction: .profileAction(configuration: .release),
            analyzeAction: .analyzeAction(configuration: .release)
        )
    ]
)
