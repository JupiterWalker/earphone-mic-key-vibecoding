// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "HeadsetHotkey",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "HeadsetHotkey", targets: ["HeadsetHotkey"])
    ],
    targets: [
        .executableTarget(name: "HeadsetHotkey")
    ],
    swiftLanguageModes: [.v5]
)
