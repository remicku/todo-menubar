// swift-tools-version: 6.4
// The tools version selects this file's API and, from 6.0 on, Swift 6 language mode.

import PackageDescription

// The app's logic: no SwiftUI, no AppKit, no user-visible string (PLAN.md §4.1).
// `swift test --package-path Packages/TodoCore` runs its tests without Xcode.
let package = Package(
    name: "TodoCore",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
    ],
    targets: [
        // Approachable concurrency matches the app target (SWIFT_APPROACHABLE_CONCURRENCY).
        // Unlike the app target, the package does not run everything on the main actor
        // by default: its types choose their own isolation (actors, @MainActor where needed).
        .target(
            name: "TodoCore",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
        .testTarget(
            name: "TodoCoreTests",
            dependencies: ["TodoCore"],
            // Sanitized API answers from the M0 spike (spike/fixtures/),
            // read with `Bundle.module`.
            resources: [.copy("Fixtures")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
