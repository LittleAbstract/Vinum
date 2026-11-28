// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Vinum",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "VinumCore", targets: ["VinumCore"]),
        .executable(name: "vinum", targets: ["vinum"]),
        .executable(name: "VinumApp", targets: ["VinumApp"]),
    ],
    targets: [
        .target(name: "VinumCore"),
        .executableTarget(name: "vinum", dependencies: ["VinumCore"]),
        .executableTarget(name: "VinumApp", dependencies: ["VinumCore"]),
    ]
)
