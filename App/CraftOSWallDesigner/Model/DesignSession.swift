import Foundation
import simd
import Observation
import CraftCore
import WallPanelEngine
import CutList

enum StyleKind: String, CaseIterable, Identifiable, Codable {
    case boardAndBatten = "Board & batten"
    case pictureFrame = "Picture frame"
    var id: String { rawValue }
}

/// Everything the user is designing right now. The engine is pure and fast, so the layout is
/// recomputed on every change instead of cached.
@Observable
final class DesignSession {
    var walls: [WallSpec] = []
    /// Where each scanned wall is in the room: wall id -> bottom-left corner, x right, y up, z into the room.
    var scannedPlacements: [String: simd_float4x4] = [:]
    var wall: WallSpec = WallSpec(width: .scanned(.inches(144)), height: .scanned(.inches(96)))
    var extent = TreatmentExtent(bottom: .inches(5.5))
    var styleKind: StyleKind = .boardAndBatten
    static let defaultBoardAndBatten = BoardAndBattenOptions(columns: 6, rows: 3, railProfile: .oneByFour, bottomRail: false)
    var boardAndBatten = DesignSession.defaultBoardAndBatten
    var pictureFrame = PictureFrameOptions()
    var cutListOptions = CutListOptions()
    /// The saved job this wall belongs to.
    var jobID: UUID?

    var design: WallDesign {
        WallDesign(wall: wall, extent: extent, style: styleKind, boardAndBatten: boardAndBatten, pictureFrame: pictureFrame)
    }

    /// Opens a saved wall with its design.
    func open(_ d: WallDesign, in job: UUID) {
        jobID = job
        walls = [d.wall]
        scannedPlacements = [:]
        wall = d.wall; extent = d.extent; styleKind = d.style
        boardAndBatten = d.boardAndBatten; pictureFrame = d.pictureFrame
    }

    /// Starts a fresh design for a new wall.
    func resetDesign() {
        styleKind = .boardAndBatten
        boardAndBatten = Self.defaultBoardAndBatten
        pictureFrame = PictureFrameOptions()
    }

    var style: PanelStyle {
        switch styleKind {
        case .boardAndBatten: return .boardAndBatten(boardAndBatten)
        case .pictureFrame: return .pictureFrame(pictureFrame)
        }
    }

    var request: WallDesignRequest { WallDesignRequest(wall: wall, extent: extent, style: style) }

    var layoutResult: Result<WallLayout, Error> {
        Result { try WallPanelEngine.layout(request) }
    }

    var scannedPlacement: simd_float4x4? { scannedPlacements[wall.id] }

    var layout: WallLayout? { try? layoutResult.get() }

    /// The wall from earlier in this visit, unless it was opened but never measured.
    var recentLayout: WallLayout? {
        guard walls.contains(where: { $0.id == wall.id }), !(isMeasuringByTaps && wall.width.source == .manual) else { return nil }
        return layout
    }

    var cutList: CutListResult? { layout.map { CutListBuilder.build($0, options: cutListOptions) } }

    var alternatives: [WallPanelEngine.Alternative] { WallPanelEngine.alternatives(request, limit: 3) }

    func select(_ w: WallSpec) {
        wall = w
        // Full-height treatments stop at a typical 5 1/2" baseboard.
        extent = TreatmentExtent(bottom: .inches(5.5))
    }

    func apply(_ alt: WallPanelEngine.Alternative) {
        switch alt.style {
        case .boardAndBatten(let o): boardAndBatten = o; styleKind = .boardAndBatten
        case .pictureFrame(let o): pictureFrame = o; styleKind = .pictureFrame
        }
    }

    func addObstruction(_ o: Obstruction) {
        // Replace a detection at nearly the same spot instead of stacking duplicates.
        wall.obstructions.removeAll { abs(($0.centerX - o.centerX).inches) < 2 && abs(($0.centerY - o.centerY).inches) < 2 }
        // Each AR visit restarts its numbering, so make the id unique on this wall.
        var added = o
        let prefix = String(o.id.prefix { !$0.isNumber })
        var n = 1
        while wall.obstructions.contains(where: { $0.id == added.id }) {
            added.id = "\(prefix)\(n)"
            n += 1
        }
        wall.obstructions.append(added)
    }

    func confirmObstruction(_ id: String, keep: Bool) {
        if keep {
            if let i = wall.obstructions.firstIndex(where: { $0.id == id }) { wall.obstructions[i].confirmed = true }
        } else {
            wall.obstructions.removeAll { $0.id == id }
        }
    }

    static let tappedWallID = "tapped"
    /// This wall gets its width from the two corner taps in AR.
    var isMeasuringByTaps: Bool { wall.id.hasPrefix(Self.tappedWallID) }

    /// One wall without a room scan. The width comes from AR; the height is a guess to verify.
    func startTappedWall() {
        resetDesign()
        let w = WallSpec(id: "\(Self.tappedWallID)-\(UUID().uuidString.prefix(6))", name: "Wall",
                         width: Measured(.feet(12), source: .manual, status: .unverified),
                         height: Measured(.feet(8), source: .manual, status: .unverified))
        walls = [w]
        scannedPlacements = [:]
        select(w)
    }

    /// Takes the size measured in AR and picks a column count that suits it.
    func setTappedWall(width: Length, height: Length?, widthIsTaped: Bool = false) {
        wall.width = widthIsTaped ? Measured(width, source: .tape, status: .verified) : Measured(width, source: .arTap)
        if let height { wall.height = Measured(height, source: .arTap) }
        boardAndBatten.columns = max(1, BoardAndBatten.columns(
            forTargetSpacing: .inches(16), regionWidth: width,
            battenWidth: boardAndBatten.battenProfile.faceWidth, edgeBattens: boardAndBatten.edgeBattens))
        boardAndBatten.targetSpacing = nil
    }

    static let demoWall = WallSpec(
        id: "demo", name: "Accent wall",
        width: .scanned(.inches(139.75)), height: .scanned(.inches(96.25)),
        openings: [Opening(id: "W1", kind: .window, x: .scanned(.inches(48)), y: .scanned(.inches(34)),
                           width: .scanned(.inches(36)), height: .scanned(.inches(50)), casingWidth: .inches(3.5))],
        obstructions: [Obstruction(id: "O1", kind: .outlet, centerX: .inches(22), centerY: .inches(16))])
}
