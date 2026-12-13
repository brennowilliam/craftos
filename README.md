# CraftOS

Spatially aware tools for finish carpenters. This repository holds the first slice of the
[CraftOS blueprint](docs/ARCHITECTURE.md): an iPhone **wall designer** that scans a wall, lays out
board and batten or picture-frame molding around doors, windows and outlets, shows it on the real
wall in AR, and produces a cut list and materials total.

![Board and batten accent wall](docs/images/accent-wall-board-and-batten.png)
![Picture-frame wainscoting](docs/images/dining-room-picture-frame.png)

## What's here

| Part | What it does | Runs on |
|---|---|---|
| `CraftCore` | Lengths (mm inside, feet-inches-sixteenths outside), measurements with source, uncertainty and verification status, wall/opening/outlet geometry | iOS, macOS, Linux |
| `WallPanelEngine` | First trade engine. Deterministic board-and-batten and picture-frame layouts, opening keep-outs, outlet conflicts, thin-reveal checks, ranked alternatives | iOS, macOS, Linux |
| `CutList` | Grouped cut list, linear stock packing with kerf and miter allowance, long rails split with scarf joints over battens, materials and cost (only with prices you supply) | iOS, macOS, Linux |
| `CraftRender` | Dimensioned SVG elevations | iOS, macOS, Linux |
| `CraftTools` | The blocks as JSON-in/JSON-out tools with JSON Schemas, ready for an agent orchestrator | iOS, macOS, Linux |
| `craft` | Command line for the tools | macOS, Linux |
| `App/` | SwiftUI iPhone/iPad app: RoomPlan scan, designer, verify, RealityKit AR preview, outlet detection hook, cut list | iOS 17, LiDAR for scan |

## Rules the code follows

- **The engine is authoritative.** Geometry, quantities and prices come from deterministic code with tests, never from a model's guess.
- **Every dimension carries provenance.** A layout is `concept` until every critical dimension is verified within tolerance (default 1/8"). Phone LiDAR is good for layout and quantities, not cuts, so scanned values never count as cut-grade. The cut list shows **DO NOT CUT** until a tape or laser confirms them.
- **No invented prices.** Material cost appears only when you supply stock prices.

## Try it

```sh
swift test                                   # 42 tests
swift run craft cutlist Examples/accent-wall-board-and-batten.json
swift run craft svg Examples/dining-room-picture-frame.json > wall.svg
swift run craft tools                        # tool descriptors for an LLM
swift run craft call wall_layout_alternatives Examples/accent-wall-board-and-batten.json
```

Lengths in JSON are numbers in millimeters or strings with units: `"96in"`, `"8' 2 1/2\""`, `"2438mm"`.

## The app

```sh
brew install xcodegen
cd App && xcodegen && open CraftOSWallDesigner.xcodeproj
```

Set your team under Signing & Capabilities and run on a LiDAR iPhone or iPad Pro. Without LiDAR (or in
the Simulator) use "Enter wall size by hand" or "Try a demo wall"; AR needs a real device.

Flow: **Scan** (RoomPlan) → **pick a wall** → **design** (style, columns, rows, profile, height; warnings
and one-tap alternatives) → **AR preview** (tap the two bottom corners; tap outlets or run detection) →
**verify** (replace scanned values with tape/laser) → **cut list** (share as text).

Outlet detection runs a Core ML object detector if `OutletDetector.mlmodel` (labels `outlet`, `switch`)
is added to the app target. Until a model is trained, outlets are tapped by hand.

## Status

The Swift package builds and its tests pass on Linux (Swift 6.1). The iOS app was written without access
to Xcode and has not been compiled yet; expect a few fixes on the first build.
