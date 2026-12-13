# Architecture

CraftOS (from the founder blueprint) is a spatially aware platform for independent finish carpenters.
This first slice builds the reusable blocks the rest of the platform needs, starting with decorative walls.

```
 capture (RoomPlan, AR taps, tape/laser)        ┐
        │  WallSpec + Measured (provenance)      │  CraftCore
        ▼                                        ┘
 trade engines (WallPanelEngine; later wainscot cap, slat walls, closets, built-ins)
        │  WallLayout: pieces, fields, keep-outs, issues, readiness
        ├──────────────► CraftRender (elevations) / RealityKit (AR)
        ▼
 CutList (cuts, stock plan, materials)  ──► estimating & proposals (next)
        │
 CraftTools (JSON Schemas)  ◄── agent orchestrator (next): voice/photos → tool calls → designs & proposals
```

## Blueprint mapping

| Blueprint area | Block here |
|---|---|
| 05 Spatial capture and measurement | `Measured` (source, uncertainty, timestamp, verification), RoomPlan import, AR corner taps, Verify screen |
| 06 Design and visualization (parametric accent wall) | `WallPanelEngine`; the formula in section 06 is a unit test |
| 07 Estimating | `CutList` materials and supplied prices; price book is next |
| 08 Production (cut lists, linear stock optimization) | `CutList` |
| Agentic layer | `CraftTools` exposes every block as a tool |

## Coordinates and units

Wall coordinates: origin at the wall's bottom-left corner at floor level, x to the right, y up, facing
the wall from inside the room. Lengths are stored in millimeters as `Double`; display is feet, inches and
sixteenths. Cut lengths are rounded to the nearest 1/16".

## Adding a trade engine

Write a function `(WallSpec, TreatmentExtent, Options) throws -> WallLayout`, reuse `LayoutSupport` for
keep-outs, clipping, outlet and reveal checks, add a `PanelStyle` case, and the cut list, renderer, AR
preview and tools work with it unchanged.
