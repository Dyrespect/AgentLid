// swift-tools-version:5.9
// AgentLid — Keep AI agents running when your MacBook lid is closed.
// Build & bundle with: ./build.sh
import PackageDescription

let package = Package(
    name: "AgentLid",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AgentLid", targets: ["AgentLid"]),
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
            name: "AgentLidChecks",
            dependencies: ["AgentLidCore"],
            path: "Sources/AgentLidChecks",
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
    ]
)
