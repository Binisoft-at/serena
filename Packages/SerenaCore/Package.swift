// swift-tools-version: 6.0
import PackageDescription

// SerenaCore: all of Serena's logic that doesn't need Apple frameworks (Foundation only) – sleep analysis,
// recovery, smart wake, alarms, imports, programs, the Thalia exchange, the tour.
// Tested with Swift Testing on Linux in CI, so keep UIKit/SwiftUI/SwiftData/HealthKit out of here.
let package = Package(
    name: "SerenaCore",
    platforms: [.iOS("26.0"), .macOS("26.0"), .watchOS("26.0")],
    products: [
        .library(name: "SerenaCore", targets: ["SerenaCore"]),
    ],
    dependencies: [
        .package(path: "../../Vendor/BinisoftKit"),
    ],
    targets: [
        .target(
            name: "SerenaCore",
            dependencies: [.product(name: "BinisoftKitCore", package: "BinisoftKit")]
        ),
        .testTarget(
            name: "SerenaCoreTests",
            dependencies: ["SerenaCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
