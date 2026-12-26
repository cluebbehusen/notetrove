// swift-tools-version: 6.2

import PackageDescription

let settings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

let package = Package(
    name: "Notetrove",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "NotebookFormat", targets: ["NotebookFormat"])
    ],
    targets: [
        .target(name: "NotebookFormat", swiftSettings: settings),
        .testTarget(name: "NotebookFormatTests", dependencies: ["NotebookFormat"], swiftSettings: settings),
    ]
)
