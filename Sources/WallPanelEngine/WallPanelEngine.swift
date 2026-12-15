import Foundation
import CraftCore

/// A wall treatment style and its options.
/// JSON: `{"type": "boardAndBatten", "options": {...}}` or `{"type": "pictureFrame", "options": {...}}`.
public enum PanelStyle: Hashable, Sendable {
    case boardAndBatten(BoardAndBattenOptions)
    case pictureFrame(PictureFrameOptions)

    public var name: String {
        switch self {
        case .boardAndBatten: return "boardAndBatten"
        case .pictureFrame: return "pictureFrame"
        }
    }
}

extension PanelStyle: Codable {
    enum CodingKeys: String, CodingKey { case type, options }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "boardAndBatten":
            self = .boardAndBatten(try c.decodeIfPresent(BoardAndBattenOptions.self, forKey: .options) ?? BoardAndBattenOptions(targetSpacing: .inches(16)))
        case "pictureFrame":
            self = .pictureFrame(try c.decodeIfPresent(PictureFrameOptions.self, forKey: .options) ?? PictureFrameOptions())
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c,
                debugDescription: "Unknown style \"\(type)\". Use boardAndBatten or pictureFrame.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .boardAndBatten(let o): try c.encode("boardAndBatten", forKey: .type); try c.encode(o, forKey: .options)
        case .pictureFrame(let o): try c.encode("pictureFrame", forKey: .type); try c.encode(o, forKey: .options)
        }
    }
}

/// One design request: a wall, the part of it to treat, and the style.
public struct WallDesignRequest: Hashable, Codable, Sendable {
    public var wall: WallSpec
    public var extent: TreatmentExtent
    public var style: PanelStyle

    public init(wall: WallSpec, extent: TreatmentExtent = TreatmentExtent(), style: PanelStyle) {
        self.wall = wall; self.extent = extent; self.style = style
    }

    enum CodingKeys: String, CodingKey { case wall, extent, style }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wall = try c.decode(WallSpec.self, forKey: .wall)
        extent = try c.decodeIfPresent(TreatmentExtent.self, forKey: .extent) ?? TreatmentExtent()
        style = try c.decode(PanelStyle.self, forKey: .style)
    }
}

/// Entry point for the wall-paneling trade engine. Deterministic: same input, same output.
public enum WallPanelEngine {
    public static let version = "0.1.0"

    public static func layout(_ request: WallDesignRequest) throws -> WallLayout {
        switch request.style {
        case .boardAndBatten(let o): return try BoardAndBatten.layout(wall: request.wall, extent: request.extent, options: o)
        case .pictureFrame(let o): return try PictureFrame.layout(wall: request.wall, extent: request.extent, options: o)
        }
    }

    /// A ranked design option.
    public struct Alternative: Hashable, Codable, Sendable {
        public var label: String
        public var style: PanelStyle
        public var score: Double
        public var layout: WallLayout
    }

    /// Tries nearby column/row counts (board and batten) or frame widths (picture frame) and ranks
    /// them: fewer covered outlets and thin reveals first, then closeness to the requested look.
    public static func alternatives(_ request: WallDesignRequest, limit: Int = 4) -> [Alternative] {
        var candidates: [(String, PanelStyle)] = []
        switch request.style {
        case .boardAndBatten(var o):
            let region = request.extent.region(in: request.wall)
            let base = o.targetSpacing.map {
                BoardAndBatten.columns(forTargetSpacing: $0, regionWidth: region.width,
                                       battenWidth: o.battenProfile.faceWidth, edgeBattens: o.edgeBattens)
            } ?? (o.columns ?? 1)
            let baseRows = o.rows
            o.targetSpacing = nil
            for c in max(1, base - 3)...(base + 3) {
                for r in Set([max(1, baseRows - 1), baseRows, baseRows + 1]).sorted() {
                    var v = o; v.columns = c; v.rows = r
                    candidates.append(("\(c) columns x \(r) row\(r == 1 ? "" : "s")", .boardAndBatten(v)))
                }
            }
        case .pictureFrame(let o):
            for dw in [-8.0, -4, 0, 4, 8] {
                for r in Set([max(1, o.rows - 1), o.rows, o.rows + 1]).sorted() {
                    var v = o
                    v.targetFrameWidth = o.targetFrameWidth + .inches(dw)
                    v.rows = r
                    guard v.targetFrameWidth > .inches(6) else { continue }
                    candidates.append(("~\(v.targetFrameWidth.formattedInches()) frames, \(r) row\(r == 1 ? "" : "s")", .pictureFrame(v)))
                }
            }
        }

        let target = request.style
        var seen = Set<[TrimPiece]>()
        var out: [Alternative] = []
        for (label, style) in candidates {
            var req = request
            req.style = style
            guard let layout = try? layout(req), !layout.hasErrors, seen.insert(layout.pieces).inserted else { continue }
            out.append(Alternative(label: label, style: style, score: score(layout, against: target, request: request), layout: layout))
        }
        return Array(out.sorted { $0.score < $1.score || ($0.score == $1.score && $0.label < $1.label) }.prefix(limit))
    }

    /// Lower is better.
    static func score(_ layout: WallLayout, against target: PanelStyle, request: WallDesignRequest) -> Double {
        var s = 0.0
        for i in layout.issues {
            switch i.code {
            case "coversObstruction": s += 100
            case "narrowReveal": s += 40
            case "unconfirmedObstruction": s += 10
            case "baySkipped": s += 5
            default: break
            }
        }
        switch target {
        case .boardAndBatten(let o):
            if let want = o.targetSpacing, let got = layout.summary.clearColumnWidth {
                s += abs(got.inches - want.inches)
            } else if let wantC = o.columns, let gotC = layout.summary.columns {
                s += Double(abs(gotC - wantC)) * 4
            }
            if let gotR = layout.summary.rows { s += Double(abs(gotR - o.rows)) * 6 }
        case .pictureFrame(let o):
            if let got = layout.summary.clearColumnWidth { s += abs(got.inches - o.targetFrameWidth.inches) }
            if let gotR = layout.summary.rows { s += Double(abs(gotR - o.rows)) * 6 }
        }
        return (s * 100).rounded() / 100
    }
}
