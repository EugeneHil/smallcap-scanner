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
        // The offline e2e harness is compiled in only by scripts/e2e-test.sh
        // (SCANNER_E2E=1 scripts/make-app.sh adds -D SCANNER_E2E); the shipped
        // bundle has no trace of it.
        .executableTarget(name: "SmallCapScannerApp", dependencies: ["SmallCapScannerCore"]),
        .executableTarget(name: "ScanCLI", dependencies: ["SmallCapScannerCore"]),
        .testTarget(name: "SmallCapScannerCoreTests", dependencies: ["SmallCapScannerCore"], resources: [.copy("Fixtures")]),
    ]
)
