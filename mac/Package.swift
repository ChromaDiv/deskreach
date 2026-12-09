// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DeskReach",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "DeskReach", path: "Sources/DeskReach")]
)
