// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Musializer",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "Musializer",
            targets: ["Musializer"]
        ),
        .library(
            name: "MusializerWidget",
            targets: ["MusializerWidget"]
        ),
    ],
    targets: [
        .target(
            name: "Musializer"
        ),
        .target(
            name: "MusializerWidget",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-e", "-Xlinker", "_main",
                ]),
            ]
        ),
    ]
)
