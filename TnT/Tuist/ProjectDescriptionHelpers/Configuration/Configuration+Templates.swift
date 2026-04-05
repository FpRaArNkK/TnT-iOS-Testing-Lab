//
//  Configuration+Templates.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription

public extension ConfigurationName {
    static let profile: ConfigurationName = .configuration("Profile")
}

public extension Configuration {
    static func defaultSettings() -> Settings {
        return Settings.settings(
            base: [
                "OTHER_LDFLAGS": "$(inherited) -ObjC",
                "CODE_SIGN_STYLE": "Automatic",
                "SWIFT_VERSION": "5.9"
            ],
            configurations: [
                .debug(name: .debug, xcconfig: .relativeToRoot("Tuist/Config/Secrets.xcconfig")),
                .release(name: .release, xcconfig: .relativeToRoot("Tuist/Config/Secrets.xcconfig")),
                // Release 최적화에 성능 측정용 컴파일 조건만 추가합니다.
                .release(
                    name: .profile,
                    settings: [
                        "ENABLE_TESTABILITY": "YES",
                        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT TNT_PERFORMANCE_VARIANTS"
                    ],
                    xcconfig: .relativeToRoot("Tuist/Config/Secrets.xcconfig")
                ),
            ],
            defaultSettings: DefaultSettings.recommended
        )
    }
    
//    static func defaultSettings() -> Settings {
//        return Settings.settings()
//    }
}
