//
//  Target+Templates.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription
@preconcurrency import ProjectDescription

public extension Target {
    private static let appName = Environment.appName
    private static let destinations = Environment.destinations
    private static let deploymentTargets = Environment.deploymentTarget
    private static let organizationName = Environment.organizationName
    
    static func staticLibraryTarget(
        name: String,
        resource: Bool = false,
        dependencies: [TargetDependency] = []
    ) -> Target {
        return Target.target(
            name: name,
            destinations: destinations,
            product: .staticLibrary,
            bundleId: "\(organizationName).\(appName).\(name)",
            deploymentTargets: deploymentTargets,
            infoPlist: .file(path: .relativeToRoot("Tuist/Config/Info.plist")),
            sources: ["Sources/**"],
            resources: resource ? ["Resources/**"] : nil,
            scripts: [.swiftLint],
            dependencies: dependencies,
            settings: resource
                ? .settings(base: ["ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS": "NO"])
                : nil
        )
    }

    static func unitTestTarget(
        name: String,
        testedTargetName: String,
        sources: SourceFilesList = ["Tests/**"],
        dependencies: [TargetDependency] = []
    ) -> Target {
        return Target.target(
            name: name,
            destinations: destinations,
            product: .unitTests,
            bundleId: "\(organizationName).\(appName).\(name)",
            deploymentTargets: deploymentTargets,
            infoPlist: .default,
            sources: sources,
            scripts: [.swiftLint],
            dependencies: [.target(name: testedTargetName)] + dependencies
        )
    }
    
    static func dynamicLibraryTarget(
        name: String,
        resource: Bool = false,
        dependencies: [TargetDependency] = [],
        mergedBinaryType: MergedBinaryType = .disabled,
        mergeable: Bool = false
    ) -> Target {
        return Target.target(
            name: name,
            destinations: destinations,
            product: .framework,
            bundleId: "\(organizationName).\(appName).\(name)",
            deploymentTargets: deploymentTargets,
            infoPlist: .file(path: .relativeToRoot("Tuist/Config/Info.plist")),
            sources: ["Sources/**"],
            resources: resource ? ["Resources/**"] : nil,
            scripts: [.swiftLint],
            dependencies: dependencies,
            mergedBinaryType: mergedBinaryType,
            mergeable: mergeable
        )
    }
    
    static func appTarget(
        dependencies: [TargetDependency] = []
    ) -> Target {
        return Target.target(
            name: appName,
            destinations: destinations,
            product: .app,
            bundleId: "com.parkminseo.TnTTestingLab",
            deploymentTargets: deploymentTargets,
            infoPlist: .file(path: .relativeToRoot("Tuist/Config/Info.plist")),
            sources: ["Sources/**"],
            resources: ["Resources/**"],
            entitlements: "\(appName).entitlements",
            scripts: [.swiftLint],
            dependencies: dependencies,
            settings: .settings(
                configurations: [
                    // Profile 앱에 측정 출처를 기록하는 plist를 사용합니다.
                    .release(
                        name: .profile,
                        settings: [
                            "INFOPLIST_FILE": "../../Tuist/Config/Info-Profile.plist"
                        ]
                    )
                ]
            )
        )
    }
}
