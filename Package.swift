// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Macable",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Macable", targets: ["Macable"]),
        .executable(name: "macable-cli", targets: ["macable-cli"]),
        .library(name: "MacableCore", targets: ["MacableCore"]),
    ],
    targets: [
        .target(
            name: "MacableCore",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "Macable",
            dependencies: ["MacableCore"],
            linkerSettings: [
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .executableTarget(
            name: "macable-cli",
            dependencies: ["MacableCore"]
        ),
        .testTarget(
            name: "MacableCoreTests",
            dependencies: ["MacableCore"]
        ),
    ]
)
