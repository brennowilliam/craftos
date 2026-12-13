import Foundation
import CraftCore

/// Picture-frame wainscoting: rectangles of mitered molding, laid out in bays between openings.
public struct PictureFrameOptions: Hashable, Codable, Sendable {
    public var profile: TrimProfile
    /// Rows of frames in full-height bays. Short bays (under a window) get one row.
    public var rows: Int
    /// Preferred outer frame width; each bay gets the frame count closest to it.
    public var targetFrameWidth: Length
    /// Gap between frames, and between frames and the region's edges or casings.
    public var margin: Length
    /// Frames smaller than this in either direction are not placed.
    public var minFrameSize: Length
    public var common: CommonOptions

    public init(profile: TrimProfile = .panelMolding, rows: Int = 1, targetFrameWidth: Length = .inches(30),
                margin: Length = .inches(4), minFrameSize: Length = .inches(8), common: CommonOptions = CommonOptions()) {
        self.profile = profile; self.rows = rows; self.targetFrameWidth = targetFrameWidth
        self.margin = margin; self.minFrameSize = minFrameSize; self.common = common
    }

    enum CodingKeys: String, CodingKey { case profile, rows, targetFrameWidth, margin, minFrameSize, common }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PictureFrameOptions()
        profile = try c.decodeIfPresent(TrimProfile.self, forKey: .profile) ?? d.profile
        rows = try c.decodeIfPresent(Int.self, forKey: .rows) ?? d.rows
        targetFrameWidth = try c.decodeIfPresent(Length.self, forKey: .targetFrameWidth) ?? d.targetFrameWidth
        margin = try c.decodeIfPresent(Length.self, forKey: .margin) ?? d.margin
        minFrameSize = try c.decodeIfPresent(Length.self, forKey: .minFrameSize) ?? d.minFrameSize
        common = try c.decodeIfPresent(CommonOptions.self, forKey: .common) ?? d.common
    }
}

public enum PictureFrame {

    /// A clear area between openings that receives its own run of frames.
    public struct Bay: Hashable, Sendable {
        public var rect: Rect
        public var marginLeft: Length
        public var marginRight: Length
    }

    /// Splits the region into bays at every opening edge. A bay next to another bay gets half
    /// the margin on that side, so neighbouring frames end up exactly one margin apart.
    public static func bays(region: Rect, keepOuts: [Rect], margin: Length) -> [Bay] {
        let ks = keepOuts.compactMap { $0.intersection(region) }
        var xs = [region.minX, region.maxX]
        for k in ks { xs += [k.minX, k.maxX] }
        xs.sort()
        var cuts: [Length] = []
        for x in xs where cuts.last.map({ !x.isApproximately($0) }) ?? true { cuts.append(x) }

        func free(over strip: Interval) -> [Interval] {
            let blocking = ks.filter { $0.xRange.overlaps(strip) }.map(\.yRange)
            return region.yRange.subtracting(blocking)
        }
        func same(_ a: [Interval], _ b: [Interval]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { $0.lower.isApproximately($1.lower) && $0.upper.isApproximately($1.upper) }
        }

        // Strips with identical free spans merge into one wider strip.
        var strips: [(x: Interval, free: [Interval])] = []
        for (a, b) in zip(cuts, cuts.dropFirst()) where (b - a).millimeters > Length.epsilon {
            let f = free(over: Interval(a, b))
            if let last = strips.last, last.x.upper.isApproximately(a), same(last.free, f) {
                strips[strips.count - 1].x.upper = b
            } else {
                strips.append((Interval(a, b), f))
            }
        }

        func neighboursFreeSpace(atX x: Length, along y: Interval) -> Bool {
            guard x > region.minX, x < region.maxX else { return false }
            let probe = Interval(x - .mm(0.5), x + .mm(0.5))
            let blocking = ks.filter { $0.xRange.overlaps(probe) }.map(\.yRange)
            return !y.subtracting(blocking).isEmpty
        }

        var out: [Bay] = []
        for s in strips {
            for y in s.free {
                let leftShared = neighboursFreeSpace(atX: s.x.lower - .mm(1), along: y)
                let rightShared = neighboursFreeSpace(atX: s.x.upper + .mm(1), along: y)
                out.append(Bay(rect: Rect(x: s.x.lower, y: y.lower, width: s.x.length, height: y.length),
                               marginLeft: leftShared ? margin / 2 : margin,
                               marginRight: rightShared ? margin / 2 : margin))
            }
        }
        return out
    }

    public static func layout(wall: WallSpec, extent: TreatmentExtent = TreatmentExtent(),
                              options o: PictureFrameOptions) throws -> WallLayout {
        let region = extent.region(in: wall)
        try LayoutSupport.validate(wall: wall, region: region)
        guard o.rows >= 1 else { throw LayoutError.invalidInput("Rows must be at least 1.") }
        guard o.targetFrameWidth.millimeters > 0 else { throw LayoutError.invalidInput("Target frame width must be positive.") }
        guard o.margin.millimeters >= 0 else { throw LayoutError.invalidInput("Margin cannot be negative.") }
        let w = o.profile.faceWidth
        let minSize = max(o.minFrameSize, w * 2 + .inches(1))

        let keepOuts = LayoutSupport.keepOuts(wall, clearance: o.common.openingClearance)
        let bays = bays(region: region, keepOuts: keepOuts, margin: o.margin)

        var pieces: [TrimPiece] = []
        var fields: [Rect] = []
        var issues: [LayoutIssue] = []
        var frameNo = 0
        var typicalWidth: Length?
        var typicalHeight: Length?

        for bay in bays {
            let b = bay.rect
            let innerW = b.width - bay.marginLeft - bay.marginRight
            let innerH = b.height - o.margin * 2
            let fullHeight = b.height >= region.height * 0.75
            let rows = fullHeight ? o.rows : 1
            let n = max(1, Int(((innerW + o.margin) / (o.targetFrameWidth + o.margin)).rounded()))
            let frameW = (innerW - o.margin * Double(n - 1)) / Double(n)
            let frameH = (innerH - o.margin * Double(rows - 1)) / Double(rows)
            guard frameW >= minSize, frameH >= minSize else {
                if b.width >= .inches(1) && b.height >= .inches(1) {
                    issues.append(LayoutIssue(.info, "baySkipped",
                        "No frame fits the \(b.width.formattedInches()) x \(b.height.formattedInches()) space at \(b.minX.formattedInches()) from the left; it stays plain."))
                }
                continue
            }
            if fullHeight, typicalWidth == nil { typicalWidth = frameW; typicalHeight = frameH }

            for r in 0..<rows {
                for col in 0..<n {
                    frameNo += 1
                    let id = "F\(frameNo)"
                    let f = Rect(x: b.minX + bay.marginLeft + (frameW + o.margin) * Double(col),
                                 y: b.minY + o.margin + (frameH + o.margin) * Double(r),
                                 width: frameW, height: frameH)
                    func piece(_ suffix: String, _ role: PieceRole, _ orient: Orientation, _ rect: Rect) -> TrimPiece {
                        TrimPiece(id: "\(id)-\(suffix)", role: role, profileId: o.profile.id, orientation: orient,
                                  rect: rect, startCut: .miter45, endCut: .miter45, groupId: id)
                    }
                    pieces.append(piece("T", .frameTop, .horizontal, Rect(x: f.minX, y: f.maxY - w, width: f.width, height: w)))
                    pieces.append(piece("B", .frameBottom, .horizontal, Rect(x: f.minX, y: f.minY, width: f.width, height: w)))
                    pieces.append(piece("L", .frameLeft, .vertical, Rect(x: f.minX, y: f.minY, width: w, height: f.height)))
                    pieces.append(piece("R", .frameRight, .vertical, Rect(x: f.maxX - w, y: f.minY, width: w, height: f.height)))
                    fields.append(f.insetBy(dx: w, dy: w))
                }
            }
        }

        if frameNo == 0 {
            issues.append(LayoutIssue(.error, "noFrames", "No frames fit this wall with the chosen margin and minimum size."))
        }
        issues += LayoutSupport.obstructionIssues(pieces: pieces, wall: wall)

        return WallLayout(
            wallId: wall.id, style: "pictureFrame", wall: wall.bounds, region: region, profiles: [o.profile],
            pieces: pieces, fields: fields, keepOuts: keepOuts, openings: wall.openings, obstructions: wall.obstructions,
            issues: issues.sorted { $0.severity > $1.severity },
            summary: LayoutSupport.summary(pieces: pieces, columns: nil, rows: o.rows, clearColumnWidth: typicalWidth,
                                           clearRowHeight: typicalHeight, frameCount: frameNo),
            readiness: Readiness.evaluate(wall, tolerance: o.common.cutTolerance))
    }
}
