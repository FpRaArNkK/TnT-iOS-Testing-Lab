//
//  Scheme+Templates.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription

extension Array where Element == Scheme {
    static var app: [Scheme] {
        let name = Environment.appName
        let deployTargets: [ConfigurationName] = [.debug, .release, .profile]
        
        return deployTargets.map {
            return .scheme(
                schemeName: "\(name)-\($0.rawValue)",
                targetName: name,
                configurationName: .configuration($0.rawValue),
                isAppTarget: true
            )
        }
    }
}

extension Scheme {
    static func scheme(
        schemeName: String,
        targetName: String,
        configurationName: ConfigurationName,
        isAppTarget: Bool = false
    ) -> Scheme {
        var testAction: TestAction?
        if !isAppTarget {
            testAction = .targets(
                [
                    .testableTarget(
                        target: .target("\(targetName)Tests"),
                        parallelization: .disabled
                    )
                ],
                configuration: configurationName,
                expandVariableFromTarget: .target(targetName),
                options: .options(
                    coverage: true,
                    codeCoverageTargets: [.target(targetName)]
                )
            )
        }
        
        return Scheme.scheme(
            name: schemeName,
            buildAction: .buildAction(targets: ["\(targetName)"]),
            testAction: testAction,
            runAction: .runAction(configuration: configurationName),
            archiveAction: .archiveAction(configuration: configurationName),
            profileAction: .profileAction(configuration: configurationName),
            analyzeAction: .analyzeAction(configuration: configurationName)
        )
    }
}

public extension Scheme {
    static func separatedTestScheme(
        name: String,
        testedTargetName: String
    ) -> Scheme {
        .scheme(
            name: name,
            buildAction: .buildAction(
                targets: [
                    .target(testedTargetName),
                    .target(name)
                ]
            ),
            testAction: .targets(
                [
                    .testableTarget(
                        target: .target(name),
                        parallelization: .disabled
                    )
                ],
                configuration: .profile,
                expandVariableFromTarget: .target(testedTargetName),
                options: .options(
                    coverage: true,
                    codeCoverageTargets: [.target(testedTargetName)]
                )
            )
        )
    }
}
