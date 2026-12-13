import SwiftUI
import CraftCore
import WallPanelEngine

/// Front elevation of a layout, drawn with Canvas. Mirrors CraftRender's SVG.
struct ElevationView: View {
    let layout: WallLayout
    var wallColor = Color(red: 0.24, green: 0.35, blue: 0.30)
    var trimColor = Color(red: 0.34, green: 0.47, blue: 0.42)

    var body: some View {
        Canvas { ctx, size in
            let wallW = layout.wall.width.inches, wallH = layout.wall.height.inches
            let scale = min(size.width / wallW, size.height / wallH)
            let ox = (size.width - wallW * scale) / 2, oy = (size.height - wallH * scale) / 2
            func pt(_ x: Length, _ y: Length) -> CGPoint {
                CGPoint(x: ox + x.inches * scale, y: oy + (wallH - y.inches) * scale)
            }
            func cg(_ r: CraftCore.Rect) -> CGRect {
                CGRect(x: ox + r.minX.inches * scale, y: oy + (wallH - r.maxY.inches) * scale,
                       width: r.width.inches * scale, height: r.height.inches * scale)
            }

            ctx.fill(Path(cg(layout.wall)), with: .color(wallColor))

            for o in layout.openings {
                ctx.fill(Path(cg(o.keepOut().intersection(layout.wall) ?? o.rect)), with: .color(Color(white: 0.95)))
                let fill: Color = o.kind == .window ? Color(red: 0.86, green: 0.91, blue: 0.94) : Color(red: 0.79, green: 0.72, blue: 0.61)
                ctx.fill(Path(cg(o.rect)), with: .color(fill))
            }

            let flagged = Set(layout.issues.filter { $0.severity >= .warning }.flatMap(\.pieceIds))
            for p in layout.pieces {
                let path: Path
                if p.startCut == .miter45 && p.endCut == .miter45 {
                    let r = p.rect, w = p.faceWidth
                    let pts: [(Length, Length)]
                    switch p.role {
                    case .frameBottom: pts = [(r.minX, r.minY), (r.maxX, r.minY), (r.maxX - w, r.maxY), (r.minX + w, r.maxY)]
                    case .frameTop: pts = [(r.minX, r.maxY), (r.maxX, r.maxY), (r.maxX - w, r.minY), (r.minX + w, r.minY)]
                    case .frameLeft: pts = [(r.minX, r.minY), (r.minX, r.maxY), (r.maxX, r.maxY - w), (r.maxX, r.minY + w)]
                    case .frameRight: pts = [(r.maxX, r.minY), (r.maxX, r.maxY), (r.minX, r.maxY - w), (r.minX, r.minY + w)]
                    default: pts = [(r.minX, r.minY), (r.maxX, r.minY), (r.maxX, r.maxY), (r.minX, r.maxY)]
                    }
                    path = Path { $0.addLines(pts.map { pt($0.0, $0.1) }); $0.closeSubpath() }
                } else {
                    path = Path(cg(p.rect))
                }
                ctx.fill(path, with: .color(trimColor))
                ctx.stroke(path, with: .color(flagged.contains(p.id) ? .orange : .black.opacity(0.25)),
                           lineWidth: flagged.contains(p.id) ? 2 : 0.5)
            }

            let conflicts = Set(layout.issues.filter { $0.code == "coversObstruction" }.compactMap(\.relatedId))
            for o in layout.obstructions {
                let r = cg(o.rect)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(.white))
                ctx.stroke(Path(roundedRect: r, cornerRadius: 1.5),
                           with: .color(conflicts.contains(o.id) ? .red : .gray),
                           style: StrokeStyle(lineWidth: conflicts.contains(o.id) ? 2 : 1, dash: o.confirmed ? [] : [3, 2]))
            }
        }
        .aspectRatio(layout.wall.width / layout.wall.height, contentMode: .fit)
    }
}
