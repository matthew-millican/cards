// swift-tools-version: 6.0
import PackageDescription

let strict: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

let package = Package(
    name: "Cards",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
        .library(name: "Persistence", targets: ["Persistence"]),
        .library(name: "Scheduling", targets: ["Scheduling"]),
        .library(name: "Grading", targets: ["Grading"]),
        .library(name: "Features", targets: ["Features"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mgriebling/SwiftMath", from: "1.7.3"),
    ],
    targets: [
        // Pure Swift: models, rules, protocols. Depends on nothing.
        .target(name: "Domain", swiftSettings: strict),
        // Rebuilding schedules after a sync replays reviews through the scheduler.
        .target(name: "Persistence", dependencies: ["Domain", "Scheduling"], swiftSettings: strict),
        .target(name: "Scheduling", dependencies: ["Domain"], swiftSettings: strict),
        .target(name: "Grading", dependencies: ["Domain"], swiftSettings: strict),
        // SwiftUI screens, view models and rich-text rendering shared by the Mac and iPad apps.
        .target(
            name: "Features",
            dependencies: ["Domain", "Scheduling", "Grading", .product(name: "SwiftMath", package: "SwiftMath")],
            swiftSettings: strict),

        .testTarget(name: "DomainTests", dependencies: ["Domain"], swiftSettings: strict),
        .testTarget(name: "FeaturesTests", dependencies: ["Features", "Domain", "Scheduling", "Grading"], swiftSettings: strict),
        .testTarget(name: "GradingTests", dependencies: ["Grading", "Domain"], swiftSettings: strict),
        .testTarget(name: "SchedulingTests", dependencies: ["Scheduling", "Domain"], swiftSettings: strict),
        .testTarget(
            name: "PersistenceTests", dependencies: ["Persistence", "Domain"], resources: [.copy("Fixtures")],
            swiftSettings: strict),
    ]
)
