// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "IWant",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "IWantCore", targets: ["IWantCore"]),
        .executable(name: "i-want", targets: ["IWantCLI"]),
        .executable(name: "IWantMenuBar", targets: ["IWantMenuBar"]),
        .executable(name: "i-want-checks", targets: ["IWantRuleChecks"])
    ],
    targets: [
        .target(
            name: "IWantCore",
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "IWantCLI",
            dependencies: ["IWantCore"]
        ),
        .executableTarget(
            name: "IWantMenuBar",
            dependencies: ["IWantCore"],
            linkerSettings: [
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "IWantRuleChecks",
            dependencies: ["IWantCore"]
        ),
        .testTarget(
            name: "IWantCoreTests",
            dependencies: ["IWantCore"],
            swiftSettings: [
                .unsafeFlags([
                    "-F", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
                ])
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-F", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
                    "-Xlinker", "-rpath",
                    "-Xlinker", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
                    "-Xlinker", "-rpath",
                    "-Xlinker", "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
                ]),
                .linkedFramework("Testing")
            ]
        )
    ]
)
