// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoursePlanner",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "CoursePlanner", targets: ["CoursePlanner"])],
    targets: [
        .executableTarget(name: "CoursePlanner"),
        .testTarget(name: "PlannerTests", dependencies: ["CoursePlanner"], path: "NativeTests"),
    ]
)
