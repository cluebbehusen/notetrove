// swift-tools-version: 6.2

import PackageDescription

let settings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

// The app has no dependencies. Linux doesn't have CryptoKit, and swift-crypto offers the same API for the tests there.
#if os(Linux)
    let packages: [Package.Dependency] = [
        .package(
            url: "https://github.com/apple/swift-crypto.git",
            revision: "df01f95c89b1e93435419ed15ffd51c9d98293db"
        ),  // 5.4.0
        .package(
            url: "https://github.com/apple/swift-asn1.git",
            revision: "298eca20ac3bff311aea140d21ee221f1cc04460"
        ),  // 1.8.1, used by swift-crypto
    ]
    let crypto: [Target.Dependency] = [.product(name: "Crypto", package: "swift-crypto")]
#else
    let packages: [Package.Dependency] = []
    let crypto: [Target.Dependency] = []
#endif

let package = Package(
    name: "Notetrove",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "NotebookFormat", targets: ["NotebookFormat"]),
        .library(name: "NotebookGeometry", targets: ["NotebookGeometry"]),
    ],
    dependencies: packages,
    targets: [
        .systemLibrary(name: "CZlib"),
        .target(name: "NotebookFormat", dependencies: ["CZlib"] + crypto, swiftSettings: settings),
        .target(name: "NotebookGeometry", dependencies: ["NotebookFormat"], swiftSettings: settings),
        .target(
            name: "TestSupport",
            dependencies: ["NotebookFormat"],
            path: "Tests/TestSupport",
            swiftSettings: settings
        ),
        .testTarget(
            name: "NotebookFormatTests",
            dependencies: ["NotebookFormat", "TestSupport"],
            swiftSettings: settings
        ),
        .testTarget(
            name: "NotebookGeometryTests",
            dependencies: ["TestSupport", "NotebookGeometry", "NotebookFormat"],
            swiftSettings: settings
        ),
    ]
)

// These need functions and frameworks that only exist on Apple's systems.
#if !os(Linux)
    package.products += [
        .library(name: "NotebookStore", targets: ["NotebookStore"]),
        .library(name: "NotebookRender", targets: ["NotebookRender"]),
        .library(name: "NotebookEditing", targets: ["NotebookEditing"]),
    ]
    package.targets += [
        .target(name: "NotebookStore", dependencies: ["NotebookFormat"], swiftSettings: settings),
        .testTarget(
            name: "NotebookStoreTests",
            dependencies: ["NotebookStore", "NotebookFormat", "TestSupport"],
            swiftSettings: settings
        ),
        .target(
            name: "NotebookRender",
            dependencies: ["NotebookFormat", "NotebookGeometry"],
            swiftSettings: settings
        ),
        .testTarget(
            name: "NotebookRenderTests",
            dependencies: ["TestSupport", "NotebookRender", "NotebookFormat"],
            swiftSettings: settings
        ),
        .target(
            name: "NotebookEditing",
            dependencies: ["NotebookFormat", "NotebookGeometry", "NotebookStore"],
            swiftSettings: settings
        ),
        .testTarget(
            name: "NotebookEditingTests",
            dependencies: ["NotebookEditing", "NotebookFormat", "NotebookStore"],
            swiftSettings: settings
        ),
    ]
#endif
