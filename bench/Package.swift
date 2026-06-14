// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "bench",
    platforms: [.macOS(.v12)],
    dependencies: [
        .package(url: "https://github.com/swhitty/FlyingFox.git", exact: "0.26.2"), // pre-1.0: pin exact
        // GCDWebServer: NO SPM support upstream (no Package.swift on any tag/master,
        // last release 3.5.4 in 2019). Would require vendoring Obj-C sources or CocoaPods.
        // See PHASE-0-RESULTS.md. bench-gcd source kept for reference, not in a target.
    ],
    targets: [
        .executableTarget(
            name: "bench-flyingfox",
            dependencies: [.product(name: "FlyingFox", package: "FlyingFox")]
        ),
    ]
)
