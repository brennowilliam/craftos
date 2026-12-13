import Foundation
import CraftCore

/// Geometry steps shared by every wall style.
enum LayoutSupport {

    static func validate(wall: WallSpec, region: Rect) throws {
        guard wall.width.value.millimeters > 0, wall.height.value.millimeters > 0 else {
            throw LayoutError.invalidInput("Wall width and height must be positive.")
        }
        guard region.width.millimeters > 0, region.height.millimeters > 0 else {
            throw LayoutError.invalidInput("The treatment area is empty. Check bottom, top and side insets.")
        }
        guard wall.bounds.contains(region) else {
            throw LayoutError.invalidInput("The treatment area extends past the wall.")
        }
    }

    /// Keep-out rectangles for every opening, clipped to the wall.
    static func keepOuts(_ wall: WallSpec, clearance: Length) -> [Rect] {
        wall.openings.compactMap { $0.keepOut(clearance: clearance).intersection(wall.bounds) }
    }

    /// Splits a piece wherever it crosses a keep-out, dropping fragments shorter than `minLength`.
    /// Returns the surviving fragments and the ids of dropped fragments (for an info note).
    static func clip(_ piece: TrimPiece, keepOuts: [Rect], minLength: Length) -> (kept: [TrimPiece], droppedShort: Int) {
        let horizontal = piece.orientation == .horizontal
        let along = horizontal ? piece.rect.xRange : piece.rect.yRange
        let across = horizontal ? piece.rect.yRange : piece.rect.xRange
        let cuts = keepOuts.compactMap { k -> Interval? in
            let kAcross = horizontal ? k.yRange : k.xRange
            guard kAcross.overlaps(across) else { return nil }
            return horizontal ? k.xRange : k.yRange
        }
        if cuts.isEmpty { return ([piece], 0) }
        let segments = along.subtracting(cuts)
        var kept: [TrimPiece] = []
        var dropped = 0
        for (i, seg) in segments.enumerated() {
            if seg.length < minLength { dropped += 1; continue }
            var p = piece
            p.id = segments.count > 1 ? "\(piece.id)\(Character(UnicodeScalar(97 + i)!))" : piece.id
            if horizontal {
                p.rect.x = seg.lower; p.rect.width = seg.length
            } else {
                p.rect.y = seg.lower; p.rect.height = seg.length
            }
            kept.append(p)
        }
        return (kept, dropped)
    }

    /// Flags trim that would cover an outlet, switch or vent.
    static func obstructionIssues(pieces: [TrimPiece], wall: WallSpec) -> [LayoutIssue] {
        var issues: [LayoutIssue] = []
        for o in wall.obstructions {
            let hits = pieces.filter { $0.rect.intersects(o.rect) }
            guard !hits.isEmpty else { continue }
            let what = o.kind == .lightSwitch ? "switch" : o.kind.rawValue
            if o.confirmed {
                issues.append(LayoutIssue(.warning, "coversObstruction",
                    "Trim covers the \(what) \(o.id) at \(o.centerX.formattedInches()) from the left, \(o.centerY.formattedInches()) up. Shift the layout, or plan a box extender and notch the trim.",
                    pieceIds: hits.map(\.id), relatedId: o.id))
            } else {
                issues.append(LayoutIssue(.info, "unconfirmedObstruction",
                    "A possible \(what) (\(o.id)) sits under the trim. Confirm or dismiss the detection.",
                    pieceIds: hits.map(\.id), relatedId: o.id))
            }
        }
        return issues
    }

    /// Flags pieces that run alongside an opening a sliver away from its casing.
    static func revealIssues(pieces: [TrimPiece], keepOuts: [Rect], minReveal: Length) -> [LayoutIssue] {
        var issues: [LayoutIssue] = []
        for p in pieces {
            let vertical = p.orientation == .vertical
            for k in keepOuts {
                // Only pieces running beside the opening (sharing its span along the piece) count.
                let alongP = vertical ? p.rect.yRange : p.rect.xRange
                let alongK = vertical ? k.yRange : k.xRange
                guard alongP.overlaps(alongK) else { continue }
                let gap = vertical ? p.rect.xRange.gap(to: k.xRange) : p.rect.yRange.gap(to: k.yRange)
                if gap.millimeters > Length.epsilon && gap < minReveal {
                    issues.append(LayoutIssue(.warning, "narrowReveal",
                        "\(p.id) runs \(gap.formattedInches()) from an opening's casing. A gap that thin looks like a mistake; change the column or row count.",
                        pieceIds: [p.id]))
                }
            }
        }
        return issues
    }

    static func summary(pieces: [TrimPiece], columns: Int?, rows: Int?, clearColumnWidth: Length?,
                        clearRowHeight: Length?, frameCount: Int?) -> LayoutSummary {
        var byProfile: [String: Length] = [:]
        for p in pieces { byProfile[p.profileId, default: .zero] += p.length }
        let total = pieces.reduce(Length.zero) { $0 + $1.length }
        return LayoutSummary(columns: columns, rows: rows, clearColumnWidth: clearColumnWidth,
                             clearRowHeight: clearRowHeight, frameCount: frameCount,
                             pieceCount: pieces.count, totalTrimLength: total, totalTrimLengthByProfile: byProfile)
    }
}
