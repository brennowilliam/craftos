// swift-tools-version:5.9
// CraftOS building blocks. Pure Swift, no dependencies, runs on iOS, macOS and Linux.
import PackageDescription

let package = Package(
    name: "CraftOS",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CraftCore", targets: ["CraftCore"]),
        .library(name: "WallPanelEngine", targets: ["WallPanelEngine"]),
        .library(name: "CutList", targets: ["CutList"]),
        .library(name: "CraftRender", targets: ["CraftRender"]),
        .library(name: "CraftTools", targets: ["CraftTools"]),
        .executable(name: "craft", targets: ["craft"]),
    ],
    targets: [
        // Units, measurements with provenance, wall geometry.
        .target(name: "CraftCore"),
        // First trade engine: board and batten, picture-frame wainscoting.
        .target(name: "WallPanelEngine", dependencies: ["CraftCore"]),
        // Cut list, linear stock optimization, materials totals.
        .target(name: "CutList", dependencies: ["CraftCore", "WallPanelEngine"]),
        // Dimensioned SVG elevations of a layout.
        .target(name: "CraftRender", dependencies: ["CraftCore", "WallPanelEngine"]),
        // JSON tool interface for the future agent orchestrator.
        .target(name: "CraftTools", dependencies: ["CraftCore", "WallPanelEngine", "CutList", "CraftRender"]),
        .executableTarget(name: "craft", dependencies: ["CraftTools", "CutList"]),

        .testTarget(name: "CraftCoreTests", dependencies: ["CraftCore"]),
        .testTarget(name: "WallPanelEngineTests", dependencies: ["WallPanelEngine"]),
        .testTarget(name: "CutListTests", dependencies: ["CutList"]),
        .testTarget(name: "CraftToolsTests", dependencies: ["CraftTools"]),
    ]
)
