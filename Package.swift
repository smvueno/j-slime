// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Slime",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "SlimeCore", targets: ["SlimeCore"]),
        .library(name: "SlimeRender", targets: ["SlimeRender"]),
        .executable(name: "Slime", targets: ["Slime"]),
        .executable(name: "SlimeStudio", targets: ["SlimeStudio"]),
    ],
    targets: [
        .target(
            name: "SlimeCore",
            resources: [.copy("Clips")]
        ),
        .target(
            name: "SlimeRender",
            dependencies: ["SlimeCore"]
        ),
        .executableTarget(
            name: "Slime",
            dependencies: ["SlimeCore", "SlimeRender"]
        ),
        .executableTarget(
            name: "SlimeStudio",
            dependencies: ["SlimeCore"]
        ),
        .testTarget(
            name: "SlimeCoreTests",
            dependencies: ["SlimeCore"]
        ),
        .testTarget(
            name: "SlimeRenderTests",
            dependencies: ["SlimeCore", "SlimeRender"]
        ),
    ]
)