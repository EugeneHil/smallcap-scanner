// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SmallCapScanner",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SmallCapScannerCore", targets: ["SmallCapScannerCore"]),
        .executable(name: "SmallCapScanner", targets: ["SmallCapScannerApp"]),
        .executable(name: "scan", targets: ["ScanCLI"]),
    ],
    targets: [
        .target(name: "SmallCapScannerCore", resources: [.process("Resources")]),
        .executableTarget(name: "SmallCapScannerApp", dependencies: ["SmallCapScannerCore"]),
        .executableTarget(name: "ScanCLI", dependencies: ["SmallCapScannerCore"]),
        .testTarget(name: "SmallCapScannerCoreTests", dependencies: ["SmallCapScannerCore"], resources: [.copy("Fixtures")]),
    ]
)
