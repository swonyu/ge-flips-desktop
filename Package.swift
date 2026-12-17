// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GEFlips",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "GEFlips", targets: ["GEFlips"])],
    targets: [
        .target(name: "ExchangeCore"),
        .executableTarget(name: "GEFlips", dependencies: ["ExchangeCore"]),
        .testTarget(name: "ExchangeCoreTests", dependencies: ["ExchangeCore"])
    ]
)
