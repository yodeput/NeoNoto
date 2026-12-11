// swift-tools-version:5.5
// Vendored from https://github.com/brunophilipe/CCNPreferencesWindowController
// (fork of https://github.com/Cormierty/CCNPreferencesWindowController), v1.4.3,
// commit e0919d0976bec60a633e4e8a7ded6535e8b7d0df.
import PackageDescription

let package = Package(
    name: "CCNPreferencesWindowController",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(
            name: "CCNPreferencesWindowController",
            targets: ["CCNPreferencesWindowController"])
    ],
    targets: [
        .target(
            name: "CCNPreferencesWindowController",
            path: "Sources/CCNPreferencesWindowController")
    ]
)
