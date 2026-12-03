// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PhishGuardSwift",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .executable(name: "PhishGuardApp", targets: ["PhishGuardApp"])
    ],
    targets: [
        .executableTarget(
            name: "PhishGuardApp",
            path: "Sources/PhishGuardApp"
        )
    ]
)
