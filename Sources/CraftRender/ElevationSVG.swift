import Foundation
import CraftCore
import WallPanelEngine

/// Renders a dimensioned front elevation of a wall layout as standalone SVG.
public enum ElevationSVG {

    public struct Style: Hashable, Codable, Sendable {
        public var wallColor: String
        public var trimColor: String
        public var showDimensions: Bool
        public var showPieceLabels: Bool
        /// Output width in pixels; height follows the wall's aspect ratio.
        public var pixelWidth: Double

        public init(wallColor: String = "#3E5A4C", trimColor: String = "#56786A", showDimensions: Bool = true,
                    showPieceLabels: Bool = false, pixelWidth: Double = 1200) {
            self.wallColor = wallColor; self.trimColor = trimColor; self.showDimensions = showDimensions
            self.showPieceLabels = showPieceLabels; self.pixelWidth = pixelWidth
        }

        enum CodingKeys: String, CodingKey { case wallColor, trimColor, showDimensions, showPieceLabels, pixelWidth }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Style()
            wallColor = try c.decodeIfPresent(String.self, forKey: .wallColor) ?? d.wallColor
            trimColor = try c.decodeIfPresent(String.self, forKey: .trimColor) ?? d.trimColor
            showDimensions = try c.decodeIfPresent(Bool.self, forKey: .showDimensions) ?? d.showDimensions
            showPieceLabels = try c.decodeIfPresent(Bool.self, forKey: .showPieceLabels) ?? d.showPieceLabels
            pixelWidth = try c.decodeIfPresent(Double.self, forKey: .pixelWidth) ?? d.pixelWidth
        }
    }

    public static func render(_ layout: WallLayout, style: Style = Style(), title: String? = nil) -> String {
        let wallW = layout.wall.width.inches, wallH = layout.wall.height.inches
        // Margins in inches of drawing space for dimensions and the title block.
        let padL = 14.0, padR = 6.0, padT = 22.0, padB = 16.0
        let totalW = wallW + padL + padR, totalH = wallH + padT + padB
        let px = style.pixelWidth
        let pxH = px * totalH / totalW
        let font = max(2.2, wallW / 55)

        // Wall coordinates (inches, y up) -> SVG coordinates (y down).
        func X(_ x: Length) -> Double { padL + x.inches }
        func Y(_ y: Length) -> Double { padT + wallH - y.inches }
        func rect(_ r: Rect, _ attrs: String) -> String {
            "<rect x=\"\(f(X(r.minX)))\" y=\"\(f(Y(r.maxY)))\" width=\"\(f(r.width.inches))\" height=\"\(f(r.height.inches))\" \(attrs)/>"
        }

        let conflictIds = Set(layout.issues.filter { $0.code == "coversObstruction" }.compactMap(\.relatedId))
        let flagged = Set(layout.issues.filter { $0.severity >= .warning }.flatMap(\.pieceIds))

        var s: [String] = []
        s.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(f(px))\" height=\"\(f(pxH))\" viewBox=\"0 0 \(f(totalW)) \(f(totalH))\" font-family=\"-apple-system, Helvetica, Arial, sans-serif\">")
        s.append("<defs><pattern id=\"glass\" width=\"4\" height=\"4\" patternUnits=\"userSpaceOnUse\" patternTransform=\"rotate(45)\"><rect width=\"4\" height=\"4\" fill=\"#DCE8F0\"/><line x1=\"0\" y1=\"0\" x2=\"0\" y2=\"4\" stroke=\"#C5D7E3\" stroke-width=\"1.2\"/></pattern>")
        s.append("<filter id=\"shadow\" x=\"-5%\" y=\"-5%\" width=\"110%\" height=\"110%\"><feDropShadow dx=\"0.25\" dy=\"0.35\" stdDeviation=\"0.25\" flood-opacity=\"0.45\"/></filter></defs>")
        s.append("<rect width=\"100%\" height=\"100%\" fill=\"#FAF8F4\"/>")

        // Wall, region and fields.
        s.append(rect(layout.wall, "fill=\"\(style.wallColor)\" stroke=\"#222\" stroke-width=\"0.3\""))

        // Openings with casing.
        for o in layout.openings {
            if let casing = o.keepOut().intersection(layout.wall) {
                s.append(rect(casing, "fill=\"#F4F1EA\" stroke=\"#9A948A\" stroke-width=\"0.2\""))
            }
            let fill = o.kind == .window ? "url(#glass)" : (o.kind == .door ? "#C9B79C" : "#2A2A2A")
            s.append(rect(o.rect, "fill=\"\(fill)\" stroke=\"#9A948A\" stroke-width=\"0.2\""))
        }

        // Trim, with a soft shadow so it reads as raised. Mitered pieces are drawn as trapezoids.
        for p in layout.pieces {
            let isFlagged = flagged.contains(p.id)
            let attrs = "fill=\"\(style.trimColor)\" stroke=\"\(isFlagged ? "#E0A020" : "#00000040")\" stroke-width=\"\(isFlagged ? 0.5 : 0.12)\" filter=\"url(#shadow)\""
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
                let list = pts.map { "\(f(X($0.0))),\(f(Y($0.1)))" }.joined(separator: " ")
                s.append("<polygon points=\"\(list)\" \(attrs)/>")
            } else {
                s.append(rect(p.rect, attrs))
            }
            if style.showPieceLabels {
                s.append("<text x=\"\(f(X(p.rect.midX)))\" y=\"\(f(Y(p.rect.midY)))\" font-size=\"\(f(font * 0.6))\" fill=\"#fff\" text-anchor=\"middle\" dominant-baseline=\"middle\">\(esc(p.id))</text>")
            }
        }

        // Outlets and switches.
        for o in layout.obstructions {
            let conflict = conflictIds.contains(o.id)
            let dash = o.confirmed ? "" : " stroke-dasharray=\"0.6 0.4\""
            s.append(rect(o.rect, "fill=\"#F7F5F0\" stroke=\"\(conflict ? "#D33" : "#555")\" stroke-width=\"\(conflict ? 0.6 : 0.25)\" rx=\"0.3\"\(dash)"))
            let cx = X(o.centerX), cy = Y(o.centerY)
            if o.kind == .outlet {
                s.append("<circle cx=\"\(f(cx))\" cy=\"\(f(cy - 0.9))\" r=\"0.55\" fill=\"none\" stroke=\"#777\" stroke-width=\"0.15\"/><circle cx=\"\(f(cx))\" cy=\"\(f(cy + 0.9))\" r=\"0.55\" fill=\"none\" stroke=\"#777\" stroke-width=\"0.15\"/>")
            } else {
                s.append("<rect x=\"\(f(cx - 0.3))\" y=\"\(f(cy - 0.6))\" width=\"0.6\" height=\"1.2\" fill=\"#999\"/>")
            }
        }

        if style.showDimensions {
            let dimColor = "#333"
            // Overall width below the wall.
            let yW = padT + wallH + 6
            s.append(dimH(x0: X(.zero), x1: X(layout.wall.maxX), y: yW, label: layout.wall.width.formattedFeetInches(), font: font, color: dimColor))
            // Overall height left of the wall.
            s.append(dimV(x: padL - 6, y0: Y(.zero), y1: Y(layout.wall.maxY), label: layout.wall.height.formattedFeetInches(), font: font, color: dimColor))
            // Treatment top, if not full height.
            if layout.region.maxY < layout.wall.maxY - .inches(0.5) {
                s.append(dimV(x: padL - 2.5, y0: Y(.zero), y1: Y(layout.region.maxY), label: layout.region.maxY.formattedInches(), font: font * 0.85, color: "#555"))
            }
            // Clear spacing label in the first field.
            if let f0 = layout.fields.first, let cw = layout.summary.clearColumnWidth, layout.style == "boardAndBatten" {
                s.append(dimH(x0: X(f0.minX), x1: X(f0.maxX), y: Y(f0.midY), label: cw.formattedInches(), font: font * 0.8, color: "#FFFFFFDD"))
            }
        }

        // Title block.
        let t = title ?? defaultTitle(layout)
        let badge = layout.readiness.level == .cutReady ? ("CUT-READY", "#2E7D32") : ("CONCEPT – VERIFY BEFORE CUTTING", "#B26A00")
        s.append("<text x=\"\(f(padL))\" y=\"\(f(padT * 0.42))\" font-size=\"\(f(font * 1.35))\" font-weight=\"600\" fill=\"#222\">\(esc(t))</text>")
        s.append("<text x=\"\(f(padL))\" y=\"\(f(padT * 0.42 + font * 1.7))\" font-size=\"\(f(font * 0.9))\" fill=\"#555\">\(esc(subtitle(layout)))</text>")
        s.append("<text x=\"\(f(padL + wallW))\" y=\"\(f(padT * 0.42))\" font-size=\"\(f(font * 0.9))\" font-weight=\"700\" fill=\"\(badge.1)\" text-anchor=\"end\">\(badge.0)</text>")
        let warnings = layout.issues.filter { $0.severity >= .warning }.count
        if warnings > 0 {
            s.append("<text x=\"\(f(padL + wallW))\" y=\"\(f(padT * 0.42 + font * 1.7))\" font-size=\"\(f(font * 0.9))\" fill=\"#B26A00\" text-anchor=\"end\">\(warnings) warning\(warnings == 1 ? "" : "s") (highlighted)</text>")
        }
        s.append("</svg>")
        return s.joined(separator: "\n")
    }

    static func defaultTitle(_ l: WallLayout) -> String {
        l.style == "boardAndBatten" ? "Board and batten" : "Picture-frame wainscoting"
    }

    static func subtitle(_ l: WallLayout) -> String {
        var parts: [String] = []
        if let c = l.summary.columns, let r = l.summary.rows { parts.append("\(c) columns x \(r) row\(r == 1 ? "" : "s")") }
        if let n = l.summary.frameCount { parts.append("\(n) frames") }
        parts.append("\(l.summary.pieceCount) pieces")
        parts.append("\(l.summary.totalTrimLength.formattedFeetInches(denominator: 2)) of trim")
        return parts.joined(separator: " · ")
    }

    static func dimH(x0: Double, x1: Double, y: Double, label: String, font: Double, color: String) -> String {
        let tick = font * 0.5
        return """
        <g stroke="\(color)" stroke-width="0.15"><line x1="\(f(x0))" y1="\(f(y))" x2="\(f(x1))" y2="\(f(y))"/><line x1="\(f(x0))" y1="\(f(y - tick))" x2="\(f(x0))" y2="\(f(y + tick))"/><line x1="\(f(x1))" y1="\(f(y - tick))" x2="\(f(x1))" y2="\(f(y + tick))"/></g><text x="\(f((x0 + x1) / 2))" y="\(f(y - font * 0.35))" font-size="\(f(font))" fill="\(color)" text-anchor="middle">\(esc(label))</text>
        """
    }

    static func dimV(x: Double, y0: Double, y1: Double, label: String, font: Double, color: String) -> String {
        let tick = font * 0.5
        let my = (y0 + y1) / 2
        return """
        <g stroke="\(color)" stroke-width="0.15"><line x1="\(f(x))" y1="\(f(y0))" x2="\(f(x))" y2="\(f(y1))"/><line x1="\(f(x - tick))" y1="\(f(y0))" x2="\(f(x + tick))" y2="\(f(y0))"/><line x1="\(f(x - tick))" y1="\(f(y1))" x2="\(f(x + tick))" y2="\(f(y1))"/></g><text x="\(f(x - font * 0.35))" y="\(f(my))" font-size="\(f(font))" fill="\(color)" text-anchor="middle" transform="rotate(-90 \(f(x - font * 0.35)) \(f(my)))">\(esc(label))</text>
        """
    }

    static func f(_ v: Double) -> String { String(format: "%.2f", v) }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
