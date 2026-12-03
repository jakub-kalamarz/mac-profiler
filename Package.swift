// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Profiler",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ProfilerCore", resources: [.copy("Resources/echarts.min.js")]),
        .executableTarget(name: "Profiler", dependencies: ["ProfilerCore"]),
        .testTarget(name: "ProfilerCoreTests", dependencies: ["ProfilerCore"]),
    ]
)
