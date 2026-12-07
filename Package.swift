// swift-tools-version:5.9
// AgentLid — Keep AI agents running when your MacBook lid is closed.
// Build & bundle with: ./build.sh (Direct) or APP_STORE=1 ./build.sh (Mac App Store + Helper)
import PackageDescription

let package = Package(
    name: "AgentLid",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AgentLid", targets: ["AgentLid"]),
        .executable(name: "AgentLidHelper", targets: ["AgentLidHelper"]),
    ],
    targets: [
        .target(name: "AgentLidCore", path: "Sources/AgentLidCore"),
        .executableTarget(
            name: "AgentLid",
            dependencies: ["AgentLidCore"],
            path: "Sources/AgentLid",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("Network"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .executableTarget(
            name: "AgentLidHelper",
            dependencies: ["AgentLidCore"],
            path: "Sources/AgentLidHelper",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "AgentLidChecks",
            dependencies: ["AgentLidCore"],
            path: "Sources/AgentLidChecks",
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
    ]
)
