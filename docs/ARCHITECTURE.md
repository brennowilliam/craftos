# Architecture

CraftOS (from the founder blueprint) is a spatially aware platform for independent finish carpenters.
This first slice builds the reusable blocks the rest of the platform needs, starting with decorative walls.

```
 capture (RoomPlan, AR taps, tape/laser)        ┐
        │  WallSpec + Measured (provenance)      │  CraftCore
        ▼                                        ┘
 trade engines (WallPanelEngine; later ones: see Roadmap)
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

## Roadmap

The goal is all finish carpentry. Accent walls come first because they exercise every shared layer on
the simplest geometry. Trade engines, in order:

| # | Engine | Adds | Status |
|---|---|---|---|
| 1 | Wall paneling: board and batten, picture frame | Trim on one flat wall | Done |
| 2 | More wainscot styles, slat walls | Cap rails, raised and flat panels, repeated slats | Planned |
| 3 | Trim takeoffs: baseboard, casing, crown | Runs around a whole room, inside and outside corners, compound miters | Planned |
| 4 | Built-ins and cabinets: closets, mudroom benches, media walls | Depth: a box and panel engine, sheet nesting, doors, drawers, hardware | Planned |
| 5 | Stairs: treads, risers, skirts, railings | Rise and run, local code checks, tight tolerances | Planned |

Layers every engine shares:

- Capture and verified measurements
- Cut list, with stock optimization for boards now and sheets from step 4
- Elevations and AR preview
- Estimating and proposals (next)
- Agent tools

Trust in measurements underpins all of it. AR and scans are for concepts; nothing is cut-ready until the
deciding dimensions are verified with a tape or laser. If AR proves too inaccurate on site, tape and laser
become the main input and AR only shows the design, with the engines unchanged.
