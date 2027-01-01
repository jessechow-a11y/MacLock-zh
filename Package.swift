// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "MacLock",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MacLock", targets: ["MacLock"]),
        .executable(name: "MacLockGuardian", targets: ["MacLockGuardian"]),
        .executable(name: "MacLockControl", targets: ["MacLockControl"]),
        .executable(name: "MacLockProtectionHelper", targets: ["MacLockProtectionHelper"]),
        .library(name: "MacLockCore", targets: ["MacLockCore"]),
    ],
    targets: [
        .target(
            name: "MacLockCore",
            resources: [
                .copy("en.lproj"),
                .copy("zh-Hans.lproj"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "MacLock",
            dependencies: ["MacLockCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .executableTarget(
            name: "MacLockGuardian",
            dependencies: ["MacLockCore"],
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        .executableTarget(name: "MacLockControl", dependencies: ["MacLockCore"]),
        .executableTarget(name: "MacLockProtectionHelper", dependencies: ["MacLockCore"]),
        .testTarget(name: "MacLockCoreTests", dependencies: ["MacLockCore"]),
    ]
)
