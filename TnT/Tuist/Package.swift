// swift-tools-version: 5.9
@preconcurrency import PackageDescription

#if TUIST
@preconcurrency import ProjectDescription

    let packageSettings = PackageSettings(
        // 패키지 그래프에서도 앱과 같은 Profile 구성을 사용합니다.
        productTypes: [:],
        baseSettings: .settings(configurations: [
            .debug(name: "Debug"),
            .release(name: "Release"),
            .release(name: "Profile")
        ])
    )
#endif

let package = Package(
    name: "TnT",
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-composable-architecture", from: "1.25.5"),
        .package(url: "https://github.com/pointfreeco/xctest-dynamic-overlay", from: "1.9.0"),
        .package(url: "https://github.com/airbnb/lottie-ios", from: "4.5.0"),
        .package(url: "https://github.com/kakao/kakao-ios-sdk.git", from: "2.20.0"),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.9.0"),
        .package(url: "https://github.com/firebase/firebase-ios-sdk", from: "11.7.0"),
        .package(url: "https://github.com/WenchaoD/FSCalendar.git", from: "2.8.4")
    ]
)
