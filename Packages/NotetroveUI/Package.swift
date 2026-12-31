// swift-tools-version: 6.2

import PackageDescription

let settings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

/// The user interface. It is a package of its own because it needs UIKit, and `swift test` runs the other package on a Mac.
let package = Package(
    name: "NotetroveUI",
    platforms: [.iOS("27.0")],
    products: [
        .library(name: "NotebookUI", targets: ["NotebookUI"])
    ],
    dependencies: [
        .package(path: "../Notetrove")
    ],
    targets: [
        .target(
            name: "NotebookUI",
            dependencies: [
                .product(name: "NotebookEditing", package: "Notetrove"),
                .product(name: "NotebookFormat", package: "Notetrove"),
                .product(name: "NotebookGeometry", package: "Notetrove"),
                .product(name: "NotebookRender", package: "Notetrove"),
                .product(name: "NotebookStore", package: "Notetrove"),
            ],
            resources: [.copy("Resources/Covers")],
            swiftSettings: settings
        ),
        .testTarget(name: "NotebookUITests", dependencies: ["NotebookUI"], swiftSettings: settings),
    ]
)
