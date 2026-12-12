// SPDX-License-Identifier: AGPL-3.0-or-later
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeyStoneCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "KeyStoneCore", targets: ["KeyStoneCore"])],
    targets: [
        .target(name: "KeyStoneCore"),
        .executableTarget(name: "KeyStoneTool", dependencies: ["KeyStoneCore"]),
        .testTarget(name: "KeyStoneCoreTests", dependencies: ["KeyStoneCore"]),
    ]
)
