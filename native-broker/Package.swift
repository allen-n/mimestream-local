// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "MimestreamLocalBroker",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "MimestreamLocalBrokerCore", targets: ["MimestreamLocalBrokerCore"]),
        .executable(name: "mimestream-local-broker", targets: ["MimestreamLocalBroker"]),
    ],
    targets: [
        .target(
            name: "MimestreamLocalBrokerCore"
        ),
        .executableTarget(
            name: "MimestreamLocalBroker",
            dependencies: ["MimestreamLocalBrokerCore"]
        ),
        .testTarget(
            name: "MimestreamLocalBrokerTests",
            dependencies: ["MimestreamLocalBrokerCore"]
        ),
    ]
)
