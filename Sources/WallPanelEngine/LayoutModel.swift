import Foundation
import CraftCore

/// The part of the wall that receives the treatment.
/// All values are distances: `bottom` and `top` from the floor, `left` and `right` insets from the corners.
public struct TreatmentExtent: Hashable, Codable, Sendable {
    /// Where the treatment starts, e.g. the top of the existing baseboard.
    public var bottom: Length
    /// Where it ends, measured from the floor. `nil` means the full wall height
    /// (minus `ceilingGap`). Wainscoting typically uses 32"–42"; tall wainscot about 60".
    public var top: Length?
    /// Space left at the ceiling when `top` is nil, e.g. for crown molding.
    public var ceilingGap: Length
    public var left: Length
    public var right: Length

    public init(bottom: Length = .zero, top: Length? = nil, ceilingGap: Length = .zero,
                left: Length = .zero, right: Length = .zero) {
        self.bottom = bottom; self.top = top; self.ceilingGap = ceilingGap; self.left = left; self.right = right
    }

    enum CodingKeys: String, CodingKey { case bottom, top, ceilingGap, left, right }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bottom = try c.decodeIfPresent(Length.self, forKey: .bottom) ?? .zero
        top = try c.decodeIfPresent(Length.self, forKey: .top)
        ceilingGap = try c.decodeIfPresent(Length.self, forKey: .ceilingGap) ?? .zero
        left = try c.decodeIfPresent(Length.self, forKey: .left) ?? .zero
        right = try c.decodeIfPresent(Length.self, forKey: .right) ?? .zero
    }

    public func region(in wall: WallSpec) -> Rect {
        let topY = top ?? (wall.height.value - ceilingGap)
        return Rect(x: left, y: bottom, width: wall.width.value - left - right, height: topY - bottom)
    }
}

public enum PieceRole: String, Codable, Sendable {
    case rail          // horizontal board in board and batten
    case batten        // vertical board in board and batten
    case frameTop, frameBottom, frameLeft, frameRight
}

public enum EndCut: String, Codable, Sendable {
    case square
    case miter45
}

public enum Orientation: String, Codable, Sendable { case horizontal, vertical }

/// One installed piece of trim, positioned on the wall.
public struct TrimPiece: Hashable, Codable, Sendable {
    public var id: String
    public var role: PieceRole
    public var profileId: String
    public var orientation: Orientation
    /// The face of the piece on the wall.
    public var rect: Rect
    public var startCut: EndCut
    public var endCut: EndCut
    /// For picture frames: which frame this piece belongs to.
    public var groupId: String?

    public init(id: String, role: PieceRole, profileId: String, orientation: Orientation, rect: Rect,
                startCut: EndCut = .square, endCut: EndCut = .square, groupId: String? = nil) {
        self.id = id; self.role = role; self.profileId = profileId; self.orientation = orientation
        self.rect = rect; self.startCut = startCut; self.endCut = endCut; self.groupId = groupId
    }

    /// Installed length along the piece (long point for mitered pieces).
    public var length: Length { orientation == .horizontal ? rect.width : rect.height }
    public var faceWidth: Length { orientation == .horizontal ? rect.height : rect.width }
}

public enum Severity: String, Codable, Sendable, Comparable {
    case info, warning, error
    private var rank: Int { switch self { case .info: 0; case .warning: 1; case .error: 2 } }
    public static func < (a: Severity, b: Severity) -> Bool { a.rank < b.rank }
}

public struct LayoutIssue: Hashable, Codable, Sendable {
    public var severity: Severity
    /// Stable machine-readable code, e.g. `negativeOpening`, `coversOutlet`.
    public var code: String
    public var message: String
    public var pieceIds: [String]
    public var relatedId: String?

    public init(_ severity: Severity, _ code: String, _ message: String, pieceIds: [String] = [], relatedId: String? = nil) {
        self.severity = severity; self.code = code; self.message = message
        self.pieceIds = pieceIds; self.relatedId = relatedId
    }
}

public enum ReadinessLevel: String, Codable, Sendable {
    /// Good for showing the customer and for quantities. Not for cutting.
    case concept
    /// Every critical dimension is verified within tolerance.
    case cutReady
}

public struct Readiness: Hashable, Codable, Sendable {
    public var level: ReadinessLevel
    public var tolerance: Length
    /// Names of measurements that must be verified before cutting.
    public var needsVerification: [String]
    public var message: String

    public static func evaluate(_ wall: WallSpec, tolerance: Length) -> Readiness {
        let pending = wall.criticalMeasurements
            .filter { !$0.measurement.isCutGrade(tolerance: tolerance) }
            .map(\.name)
        if pending.isEmpty {
            return Readiness(level: .cutReady, tolerance: tolerance, needsVerification: [],
                             message: "All critical dimensions verified within \(tolerance.formattedInches(denominator: 32)).")
        }
        return Readiness(level: .concept, tolerance: tolerance, needsVerification: pending,
                         message: "Concept only. Verify with a tape or laser before cutting: \(pending.joined(separator: ", ")).")
    }
}

/// Summary numbers a person or an agent can read without walking the pieces.
public struct LayoutSummary: Hashable, Codable, Sendable {
    public var columns: Int?
    public var rows: Int?
    /// Clear space between battens (board and batten) or typical frame width (picture frame).
    public var clearColumnWidth: Length?
    public var clearRowHeight: Length?
    public var frameCount: Int?
    public var pieceCount: Int
    public var totalTrimLength: Length
    public var totalTrimLengthByProfile: [String: Length]
}

/// The output of a trade engine for one wall: authoritative geometry for preview, cut list and pricing.
public struct WallLayout: Hashable, Codable, Sendable {
    public var wallId: String
    public var style: String
    public var wall: Rect
    public var region: Rect
    public var profiles: [TrimProfile]
    public var pieces: [TrimPiece]
    /// The open fields between trim (what gets painted as "panels").
    public var fields: [Rect]
    /// Areas the treatment keeps clear of (openings plus casing).
    public var keepOuts: [Rect]
    public var openings: [Opening]
    public var obstructions: [Obstruction]
    public var issues: [LayoutIssue]
    public var summary: LayoutSummary
    public var readiness: Readiness

    public var hasErrors: Bool { issues.contains { $0.severity == .error } }

    public func profile(_ id: String) -> TrimProfile? { profiles.first { $0.id == id } }
}

/// Settings shared by all wall styles.
public struct CommonOptions: Hashable, Codable, Sendable {
    /// Extra gap kept between trim and an opening's casing.
    public var openingClearance: Length
    /// Pieces shorter than this after working around openings are dropped.
    public var minPieceLength: Length
    /// A field narrower than this next to an opening reads as a mistake; flag it.
    public var minReveal: Length
    /// Tolerance used to decide whether measurements are cut-grade.
    public var cutTolerance: Length

    public init(openingClearance: Length = .zero, minPieceLength: Length = .inches(3),
                minReveal: Length = .inches(1.5), cutTolerance: Length = .inches(1.0 / 8)) {
        self.openingClearance = openingClearance; self.minPieceLength = minPieceLength
        self.minReveal = minReveal; self.cutTolerance = cutTolerance
    }

    enum CodingKeys: String, CodingKey { case openingClearance, minPieceLength, minReveal, cutTolerance }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CommonOptions()
        openingClearance = try c.decodeIfPresent(Length.self, forKey: .openingClearance) ?? d.openingClearance
        minPieceLength = try c.decodeIfPresent(Length.self, forKey: .minPieceLength) ?? d.minPieceLength
        minReveal = try c.decodeIfPresent(Length.self, forKey: .minReveal) ?? d.minReveal
        cutTolerance = try c.decodeIfPresent(Length.self, forKey: .cutTolerance) ?? d.cutTolerance
    }
}

public enum LayoutError: Error, Equatable, CustomStringConvertible {
    case invalidInput(String)
    public var description: String {
        switch self { case .invalidInput(let s): return s }
    }
}
