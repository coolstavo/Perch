// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Perch",
    platforms: [.macOS("26.0")],
    targets: [.executableTarget(name: "Perch", path: "Sources/Perch")]
)
