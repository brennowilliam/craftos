import SwiftUI
import UIKit
import CraftCore
import WallPanelEngine

/// Front elevation in the style of a shop drawing: thin lines, light fills and dimension strings.
struct ShopDrawing: View {
    let layout: WallLayout
    var showsDimensions = true

    /// Space around the wall for dimensions, in points.
    private var margin: EdgeInsets {
        showsDimensions ? EdgeInsets(top: 30, leading: 34, bottom: 34, trailing: 40) : EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
    }

    var aspectRatio: CGFloat {
        let m = margin, nominal: CGFloat = 360
        let scale = (nominal - m.leading - m.trailing) / layout.wall.width.inches
        return nominal / (layout.wall.height.inches * scale + m.top + m.bottom)
    }

    var body: some View {
        Canvas { ctx, size in draw(&ctx, size) }
            .aspectRatio(aspectRatio, contentMode: .fit)
            .background(Color.white)
            .environment(\.colorScheme, .light)
    }

    private static let ink = Color(white: 0.12)
    private static let dim = Color(red: 0.18, green: 0.32, blue: 0.27)
    private static let trimFill = Color(red: 0.93, green: 0.89, blue: 0.82)
    private static let wallFill = Color(white: 0.965)

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let m = margin
        let wallW = layout.wall.width.inches, wallH = layout.wall.height.inches
        let scale = min((size.width - m.leading - m.trailing) / wallW, (size.height - m.top - m.bottom) / wallH)
        let ox = m.leading + (size.width - m.leading - m.trailing - wallW * scale) / 2
        let oy = m.top + (size.height - m.top - m.bottom - wallH * scale) / 2
        func x(_ v: Length) -> CGFloat { ox + v.inches * scale }
        func y(_ v: Length) -> CGFloat { oy + (wallH - v.inches) * scale }
        func cg(_ r: CraftCore.Rect) -> CGRect {
            CGRect(x: x(r.minX), y: y(r.maxY), width: r.width.inches * scale, height: r.height.inches * scale)
        }
        let line = max(0.5, min(1, scale * 0.5))

        // Wall and floor.
        let wallRect = cg(layout.wall)
        ctx.fill(Path(wallRect), with: .color(Self.wallFill))
        ctx.stroke(Path(wallRect), with: .color(Self.ink), lineWidth: line * 1.4)
        var floor = Path()
        floor.move(to: CGPoint(x: wallRect.minX - 8, y: wallRect.maxY)); floor.addLine(to: CGPoint(x: wallRect.maxX + 8, y: wallRect.maxY))
        ctx.stroke(floor, with: .color(Self.ink), lineWidth: line * 2)

        // Openings: white with a light cross, labelled.
        for o in layout.openings {
            let r = cg(o.rect)
            if let k = o.keepOut().intersection(layout.wall) { ctx.stroke(Path(cg(k)), with: .color(Self.ink.opacity(0.35)), lineWidth: line) }
            ctx.fill(Path(r), with: .color(.white))
            var cross = Path()
            cross.move(to: r.origin); cross.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            cross.move(to: CGPoint(x: r.maxX, y: r.minY)); cross.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            ctx.stroke(cross, with: .color(Self.ink.opacity(0.15)), lineWidth: line)
            ctx.stroke(Path(r), with: .color(Self.ink), lineWidth: line)
            if showsDimensions, r.width > 44 {
                let name = "\(o.kind.rawValue.uppercased()) \(o.id)"
                let sizeText = "\(o.width.value.formattedInches(denominator: 4)) × \(o.height.value.formattedInches(denominator: 4))"
                label(&ctx, name, at: CGPoint(x: r.midX, y: r.midY - 6), size: 8, weight: .semibold)
                label(&ctx, sizeText, at: CGPoint(x: r.midX, y: r.midY + 6), size: 8)
            }
        }

        // Trim pieces.
        let flagged = Set(layout.issues.filter { $0.severity >= .warning }.flatMap(\.pieceIds))
        for p in layout.pieces {
            let path = piecePath(p, x: x, y: y, cg: cg)
            ctx.fill(path, with: .color(Self.trimFill))
            ctx.stroke(path, with: .color(flagged.contains(p.id) ? .orange : Self.ink), lineWidth: flagged.contains(p.id) ? 1.6 : line)
        }

        // Outlets and switches.
        let conflicts = Set(layout.issues.filter { $0.code == "coversObstruction" }.compactMap(\.relatedId))
        for o in layout.obstructions {
            let r = cg(o.rect)
            ctx.fill(Path(r), with: .color(.white))
            ctx.stroke(Path(r), with: .color(conflicts.contains(o.id) ? .red : Self.ink),
                       style: StrokeStyle(lineWidth: conflicts.contains(o.id) ? 1.4 : line, dash: o.confirmed ? [] : [2, 1.5]))
        }

        guard showsDimensions else { return }

        // Overall width below, height on the left.
        dimension(&ctx, from: CGPoint(x: wallRect.minX, y: wallRect.maxY + 20), to: CGPoint(x: wallRect.maxX, y: wallRect.maxY + 20),
                  extendFrom: wallRect.maxY + 4, labels: [layout.wall.width.formattedFeetInches(denominator: 8)])
        dimension(&ctx, from: CGPoint(x: wallRect.minX - 20, y: wallRect.maxY), to: CGPoint(x: wallRect.minX - 20, y: wallRect.minY),
                  extendFrom: wallRect.minX - 4, labels: [layout.wall.height.formattedFeetInches(denominator: 8)])

        // Clear spaces between vertical pieces, along the top.
        let verticals = unique(layout.pieces.filter { $0.orientation == .vertical }.map { ($0.rect.minX, $0.rect.maxX) })
        if !verticals.isEmpty, verticals.count <= 40 {
            var stops = [layout.region.minX]
            for v in verticals { stops += [v.0, v.1] }
            stops.append(layout.region.maxX)
            var merged: [Length] = []
            for v in stops.sorted() where merged.last.map({ abs((v - $0).inches) > 1.0 / 32 }) ?? true { merged.append(v) }
            stops = merged
            let labels = zip(stops, stops.dropFirst()).map { a, b -> String? in
                let gap = b - a
                let isPiece = verticals.contains { abs(($0.0 - a).inches) < 1.0 / 32 && abs(($0.1 - b).inches) < 1.0 / 32 }
                return isPiece || gap.inches < 0.1 ? nil : gap.formattedInches(denominator: 8)
            }
            chain(&ctx, stops.map(x), at: wallRect.minY - 14, horizontal: true, labels: labels, extendFrom: wallRect.minY - 3)
        }

        // Heights of horizontal pieces, on the right, from the floor.
        let tops = unique(layout.pieces.filter { $0.orientation == .horizontal }.map { ($0.rect.maxY, $0.rect.maxY) }).map(\.0)
        if !tops.isEmpty, tops.count <= 12 {
            let stops = [Length.zero] + tops.sorted()
            let labels = zip(stops, stops.dropFirst()).map { a, b -> String? in (b - a).formattedInches(denominator: 8) }
            chain(&ctx, stops.map(y), at: wallRect.maxX + 16, horizontal: false, labels: labels, extendFrom: wallRect.maxX + 3)
        }
    }

    private func unique(_ ranges: [(Length, Length)]) -> [(Length, Length)] {
        var out: [(Length, Length)] = []
        for r in ranges.sorted(by: { $0.0 < $1.0 }) where !out.contains(where: { abs(($0.0 - r.0).inches) < 1.0 / 32 && abs(($0.1 - r.1).inches) < 1.0 / 32 }) {
            out.append(r)
        }
        return out
    }

    private func piecePath(_ p: TrimPiece, x: (Length) -> CGFloat, y: (Length) -> CGFloat, cg: (CraftCore.Rect) -> CGRect) -> Path {
        guard p.startCut == .miter45 && p.endCut == .miter45 else { return Path(cg(p.rect)) }
        let r = p.rect, w = p.faceWidth
        let pts: [(Length, Length)]
        switch p.role {
        case .frameBottom: pts = [(r.minX, r.minY), (r.maxX, r.minY), (r.maxX - w, r.maxY), (r.minX + w, r.maxY)]
        case .frameTop: pts = [(r.minX, r.maxY), (r.maxX, r.maxY), (r.maxX - w, r.minY), (r.minX + w, r.minY)]
        case .frameLeft: pts = [(r.minX, r.minY), (r.minX, r.maxY), (r.maxX, r.maxY - w), (r.maxX, r.minY + w)]
        case .frameRight: pts = [(r.maxX, r.minY), (r.maxX, r.maxY), (r.minX, r.maxY - w), (r.minX, r.minY + w)]
        default: return Path(cg(r))
        }
        return Path { $0.addLines(pts.map { CGPoint(x: x($0.0), y: y($0.1)) }); $0.closeSubpath() }
    }

    private func dimension(_ ctx: inout GraphicsContext, from a: CGPoint, to b: CGPoint, extendFrom: CGFloat, labels: [String]) {
        chain(&ctx, a.y == b.y ? [a.x, b.x] : [a.y, b.y], at: a.y == b.y ? a.y : a.x, horizontal: a.y == b.y, labels: labels, extendFrom: extendFrom, size: 10)
    }

    /// A dimension line through `stops`, with extension lines and tick marks, labelled per segment.
    private func chain(_ ctx: inout GraphicsContext, _ stops: [CGFloat], at offset: CGFloat, horizontal: Bool, labels: [String?],
                       extendFrom: CGFloat, size: CGFloat = 8) {
        func pt(_ s: CGFloat, _ o: CGFloat) -> CGPoint { horizontal ? CGPoint(x: s, y: o) : CGPoint(x: o, y: s) }
        var p = Path()
        p.move(to: pt(stops.first ?? 0, offset)); p.addLine(to: pt(stops.last ?? 0, offset))
        for s in stops {
            p.move(to: pt(s, extendFrom)); p.addLine(to: pt(s, offset + (offset > extendFrom ? 3 : -3)))
            let t = pt(s, offset)
            p.move(to: CGPoint(x: t.x - 2.5, y: t.y + 2.5)); p.addLine(to: CGPoint(x: t.x + 2.5, y: t.y - 2.5))
        }
        ctx.stroke(p, with: .color(Self.dim), lineWidth: 0.6)
        for (i, text) in labels.enumerated() {
            guard let text, i + 1 < stops.count else { continue }
            let mid = (stops[i] + stops[i + 1]) / 2, room = abs(stops[i + 1] - stops[i])
            let resolved = ctx.resolve(Text(text).font(.system(size: size, weight: .medium)).monospacedDigit().foregroundStyle(Self.dim))
            let w = resolved.measure(in: CGSize(width: 400, height: 40))
            guard w.width + 2 < room || stops.count == 2 else { continue }
            if horizontal {
                let c = CGPoint(x: mid, y: offset - w.height / 2 - 1)
                ctx.fill(Path(CGRect(x: c.x - w.width / 2 - 2, y: c.y - w.height / 2, width: w.width + 4, height: w.height)), with: .color(.white))
                ctx.draw(resolved, at: c)
            } else {
                var r = ctx
                r.translateBy(x: offset + w.height / 2 + 1, y: mid)
                r.rotate(by: .degrees(-90))
                r.fill(Path(CGRect(x: -w.width / 2 - 2, y: -w.height / 2, width: w.width + 4, height: w.height)), with: .color(.white))
                r.draw(resolved, at: .zero)
            }
        }
    }

    private func label(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint, size: CGFloat, weight: Font.Weight = .regular) {
        ctx.draw(Text(text).font(.system(size: size, weight: weight)).foregroundStyle(Self.ink.opacity(0.7)), at: p)
    }
}

/// The drawing full screen, with pinch to zoom.
struct DrawingViewer: View {
    let layout: WallLayout
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZoomContainer(aspect: ShopDrawing(layout: layout).aspectRatio) { ShopDrawing(layout: layout) }
                .background(Color(white: 0.93))
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct ZoomContainer<Content: View>: UIViewRepresentable {
    let aspect: CGFloat
    @ViewBuilder var content: Content

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.maximumZoomScale = 6
        scroll.minimumZoomScale = 1
        scroll.delegate = context.coordinator
        scroll.backgroundColor = .clear
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        scroll.addSubview(host.view)
        context.coordinator.host = host
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.host?.rootView = content
        context.coordinator.aspect = aspect
        DispatchQueue.main.async { context.coordinator.layout(scroll) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var host: UIHostingController<Content>?
        var aspect: CGFloat = 1
        private var laidOut = CGSize.zero

        func layout(_ scroll: UIScrollView) {
            guard let view = host?.view, scroll.bounds.size != laidOut, scroll.bounds.width > 0 else { return }
            laidOut = scroll.bounds.size
            let b = scroll.bounds.inset(by: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
            var size = CGSize(width: b.width, height: b.width / aspect)
            if size.height > b.height { size = CGSize(width: b.height * aspect, height: b.height) }
            scroll.zoomScale = 1
            view.frame = CGRect(origin: .zero, size: size)
            scroll.contentSize = size
            center(scroll)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { host?.view }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { center(scrollView) }

        private func center(_ scroll: UIScrollView) {
            let s = scroll.contentSize
            scroll.contentInset = UIEdgeInsets(top: max(0, (scroll.bounds.height - s.height) / 2), left: max(0, (scroll.bounds.width - s.width) / 2),
                                               bottom: 0, right: 0)
        }
    }
}
