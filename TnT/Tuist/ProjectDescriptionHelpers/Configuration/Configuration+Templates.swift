//
//  Configuration+Templates.swift
//  Packages
//
//  Created by 박서연 on 1/3/25.
//

@preconcurrency import ProjectDescription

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
            ],
            defaultSettings: DefaultSettings.recommended
        )
    }
    
//    static func defaultSettings() -> Settings {
//        return Settings.settings()
//    }
}

