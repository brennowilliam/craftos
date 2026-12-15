import Foundation
import CraftCore

/// Board and batten (grid accent wall): continuous horizontal rails, vertical battens between them.
///
/// With trim width t, region W x H, C columns and R rows, and all rails and edge battens present,
/// the clear openings are (W − (C+1)t)/C wide and (H − (R+1)t)/R tall, and the total trim
/// length is (R+1)W + (C+1)[H − (R+1)t] before working around openings.
public struct BoardAndBattenOptions: Hashable, Codable, Sendable {
    /// Number of columns (fields across). Ignored when `targetSpacing` is set.
    public var columns: Int?
    /// Preferred clear space between battens; the engine picks the column count closest to it.
    public var targetSpacing: Length?
    /// Number of rows (fields up). 1 gives classic vertical board and batten.
    public var rows: Int
    public var battenProfile: TrimProfile
    /// Defaults to the batten profile.
    public var railProfile: TrimProfile?
    public var topRail: Bool
    /// Set false when the existing baseboard serves as the bottom rail.
    public var bottomRail: Bool
    /// Battens at the far left and right of the region.
    public var edgeBattens: Bool
    public var common: CommonOptions

    public init(columns: Int? = nil, targetSpacing: Length? = nil, rows: Int = 1,
                battenProfile: TrimProfile = .oneByThree, railProfile: TrimProfile? = nil,
                topRail: Bool = true, bottomRail: Bool = true, edgeBattens: Bool = true,
                common: CommonOptions = CommonOptions()) {
        self.columns = columns; self.targetSpacing = targetSpacing; self.rows = rows
        self.battenProfile = battenProfile; self.railProfile = railProfile
        self.topRail = topRail; self.bottomRail = bottomRail; self.edgeBattens = edgeBattens
        self.common = common
    }

    enum CodingKeys: String, CodingKey {
        case columns, targetSpacing, rows, battenProfile, railProfile, topRail, bottomRail, edgeBattens, common
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        columns = try c.decodeIfPresent(Int.self, forKey: .columns)
        targetSpacing = try c.decodeIfPresent(Length.self, forKey: .targetSpacing)
        rows = try c.decodeIfPresent(Int.self, forKey: .rows) ?? 1
        battenProfile = try c.decodeIfPresent(TrimProfile.self, forKey: .battenProfile) ?? .oneByThree
        railProfile = try c.decodeIfPresent(TrimProfile.self, forKey: .railProfile)
        topRail = try c.decodeIfPresent(Bool.self, forKey: .topRail) ?? true
        bottomRail = try c.decodeIfPresent(Bool.self, forKey: .bottomRail) ?? true
        edgeBattens = try c.decodeIfPresent(Bool.self, forKey: .edgeBattens) ?? true
        common = try c.decodeIfPresent(CommonOptions.self, forKey: .common) ?? CommonOptions()
        if columns == nil && targetSpacing == nil { targetSpacing = .inches(16) }
    }

    var rail: TrimProfile { railProfile ?? battenProfile }
}

public enum BoardAndBatten {

    /// Column count whose clear spacing is closest to `target`.
    public static func columns(forTargetSpacing target: Length, regionWidth: Length,
                               battenWidth: Length, edgeBattens: Bool) -> Int {
        // edge battens: W = C*s + (C+1)t  ->  C = (W - t)/(s + t)
        // no edges:     W = C*s + (C-1)t  ->  C = (W + t)/(s + t)
        let w = regionWidth.millimeters, t = battenWidth.millimeters, s = target.millimeters
        let exact = edgeBattens ? (w - t) / (s + t) : (w + t) / (s + t)
        let lo = max(1, Int(exact.rounded(.down))), hi = max(1, Int(exact.rounded(.up)))
        func spacing(_ c: Int) -> Double { edgeBattens ? (w - Double(c + 1) * t) / Double(c) : (w - Double(c - 1) * t) / Double(c) }
        return abs(spacing(lo) - s) <= abs(spacing(hi) - s) ? lo : hi
    }

    public static func layout(wall: WallSpec, extent: TreatmentExtent = TreatmentExtent(),
                              options o: BoardAndBattenOptions) throws -> WallLayout {
        let region = extent.region(in: wall)
        try LayoutSupport.validate(wall: wall, region: region)
        guard o.rows >= 1 else { throw LayoutError.invalidInput("Rows must be at least 1.") }

        let tb = o.battenProfile.faceWidth, tr = o.rail.faceWidth
        let C: Int
        if let s = o.targetSpacing {
            guard s.millimeters > 0 else { throw LayoutError.invalidInput("Target spacing must be positive.") }
            C = columns(forTargetSpacing: s, regionWidth: region.width, battenWidth: tb, edgeBattens: o.edgeBattens)
        } else {
            C = o.columns ?? 1
        }
        guard C >= 1 else { throw LayoutError.invalidInput("Columns must be at least 1.") }
        let R = o.rows

        var issues: [LayoutIssue] = []
        let battenCount = o.edgeBattens ? C + 1 : C - 1
        let railCount = (R - 1) + (o.topRail ? 1 : 0) + (o.bottomRail ? 1 : 0)
        let clearW = (region.width - tb * Double(battenCount)) / Double(C)
        let clearH = (region.height - tr * Double(railCount)) / Double(R)
        if clearW.millimeters <= 0 || clearH.millimeters <= 0 {
            throw LayoutError.invalidInput(
                "Negative opening: \(C) columns x \(R) rows of \(tb.formattedInches()) trim do not fit in \(region.width.formattedFeetInches()) x \(region.height.formattedFeetInches()). Use fewer columns or rows.")
        }

        // Rails, bottom to top. Track each row's clear band.
        var pieces: [TrimPiece] = []
        var rowBands: [Interval] = []
        var y = region.minY
        var railIndex = 0
        func addRail() {
            railIndex += 1
            pieces.append(TrimPiece(id: "R\(railIndex)", role: .rail, profileId: o.rail.id, orientation: .horizontal,
                                    rect: Rect(x: region.minX, y: y, width: region.width, height: tr)))
            y += tr
        }
        if o.bottomRail { addRail() }
        for r in 0..<R {
            rowBands.append(Interval(y, y + clearH))
            y += clearH
            if r < R - 1 || o.topRail { addRail() }
        }

        // Batten x positions, left to right.
        var battenXs: [Length] = []
        var columnBands: [Interval] = []
        var x = region.minX
        if o.edgeBattens { battenXs.append(x); x += tb }
        for col in 0..<C {
            columnBands.append(Interval(x, x + clearW))
            x += clearW
            if col < C - 1 || o.edgeBattens { battenXs.append(x); x += tb }
        }

        // Battens are segmented: one piece per row between rails.
        var battenPieces: [TrimPiece] = []
        for (i, bx) in battenXs.enumerated() {
            for (r, band) in rowBands.enumerated() {
                battenPieces.append(TrimPiece(
                    id: "B\(i + 1)" + (R > 1 ? "-\(r + 1)" : ""), role: .batten, profileId: o.battenProfile.id,
                    orientation: .vertical, rect: Rect(x: bx, y: band.lower, width: tb, height: band.length)))
            }
        }
        pieces += battenPieces

        // Work around openings.
        let keepOuts = LayoutSupport.keepOuts(wall, clearance: o.common.openingClearance)
        var clipped: [TrimPiece] = []
        var droppedShort = 0
        for p in pieces {
            let r = LayoutSupport.clip(p, keepOuts: keepOuts, minLength: o.common.minPieceLength)
            clipped += r.kept
            droppedShort += r.droppedShort
        }
        if droppedShort > 0 {
            issues.append(LayoutIssue(.info, "shortPiecesDropped",
                "\(droppedShort) piece(s) shorter than \(o.common.minPieceLength.formattedInches()) next to openings were left out."))
        }
        // Fields: clear rectangles not fully hidden by an opening.
        var fields: [Rect] = []
        for rb in rowBands {
            for cb in columnBands {
                let f = Rect(x: cb.lower, y: rb.lower, width: cb.length, height: rb.length)
                if !keepOuts.contains(where: { $0.contains(f) }) { fields.append(f) }
            }
        }

        issues += LayoutSupport.revealIssues(pieces: clipped, keepOuts: keepOuts, minReveal: o.common.minReveal)
        issues += LayoutSupport.obstructionIssues(pieces: clipped, wall: wall)

        let profiles = o.rail.id == o.battenProfile.id ? [o.battenProfile] : [o.rail, o.battenProfile]
        return WallLayout(
            wallId: wall.id, style: "boardAndBatten", wall: wall.bounds, region: region, profiles: profiles,
            pieces: clipped, fields: fields, keepOuts: keepOuts, openings: wall.openings, obstructions: wall.obstructions,
            issues: issues.sorted { $0.severity > $1.severity },
            summary: LayoutSupport.summary(pieces: clipped, columns: C, rows: R, clearColumnWidth: clearW,
                                           clearRowHeight: clearH, frameCount: nil),
            readiness: Readiness.evaluate(wall, tolerance: o.common.cutTolerance))
    }
}
