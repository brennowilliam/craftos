import XCTest
import CraftCore
@testable import WallPanelEngine

final class BoardAndBattenTests: XCTestCase {
    let t = Length.inches(2.5)

    func testBlueprintFormula() throws {
        // W=120, H=96, t=2.5, C=4, R=3.
        let o = BoardAndBattenOptions(columns: 4, rows: 3)
        let l = try BoardAndBatten.layout(wall: Fixtures.plainWall(), options: o)
        XCTAssertEqual(l.summary.clearColumnWidth!.inches, (120 - 5 * 2.5) / 4, accuracy: 1e-9)
        XCTAssertEqual(l.summary.clearRowHeight!.inches, (96 - 4 * 2.5) / 3, accuracy: 1e-9)
        // (R+1)W + (C+1)[H − (R+1)t]
        XCTAssertEqual(Fixtures.totalLength(l), 4 * 120 + 5 * (96 - 4 * 2.5), accuracy: 1e-6)
        XCTAssertEqual(l.pieces.filter { $0.role == .rail }.count, 4)
        XCTAssertEqual(l.pieces.filter { $0.role == .batten }.count, 5 * 3)
        XCTAssertEqual(l.fields.count, 12)
        XCTAssertTrue(l.issues.isEmpty, "\(l.issues)")
    }

    func testPiecesTileTheRegionWithoutOverlap() throws {
        let l = try BoardAndBatten.layout(wall: Fixtures.plainWall(), options: BoardAndBattenOptions(columns: 5, rows: 2))
        for (i, a) in l.pieces.enumerated() {
            XCTAssertTrue(l.region.contains(a.rect), "\(a.id) leaves the region")
            for b in l.pieces[(i + 1)...] { XCTAssertFalse(a.rect.intersects(b.rect), "\(a.id) overlaps \(b.id)") }
        }
        let trimArea = l.pieces.reduce(0) { $0 + $1.rect.area }
        let fieldArea = l.fields.reduce(0) { $0 + $1.area }
        XCTAssertEqual(trimArea + fieldArea, l.region.area, accuracy: 1)
    }

    func testTargetSpacingPicksClosestColumnCount() throws {
        // (120 - 2.5) / (16 + 2.5) = 6.35 -> 6 columns, clear 16.375"
        let l = try BoardAndBatten.layout(wall: Fixtures.plainWall(), options: BoardAndBattenOptions(targetSpacing: .inches(16)))
        XCTAssertEqual(l.summary.columns, 6)
        XCTAssertEqual(l.summary.clearColumnWidth!.inches, (120 - 7 * 2.5) / 6, accuracy: 1e-9)
    }

    func testBaseboardAsBottomRailAndNoEdgeBattens() throws {
        let o = BoardAndBattenOptions(columns: 4, rows: 1, bottomRail: false, edgeBattens: false)
        let extent = TreatmentExtent(bottom: .inches(5.5), top: .inches(60))
        let l = try BoardAndBatten.layout(wall: Fixtures.plainWall(), extent: extent, options: o)
        XCTAssertEqual(l.pieces.filter { $0.role == .rail }.count, 1)
        XCTAssertEqual(l.pieces.filter { $0.role == .batten }.count, 3)
        XCTAssertEqual(l.summary.clearColumnWidth!.inches, (120 - 3 * 2.5) / 4, accuracy: 1e-9)
        let top = l.pieces.first { $0.role == .rail }!
        XCTAssertEqual(top.rect.maxY.inches, 60, accuracy: 1e-9)
        XCTAssertEqual(l.pieces.first { $0.role == .batten }!.rect.minY.inches, 5.5, accuracy: 1e-9)
    }

    func testNegativeOpeningIsRejected() {
        XCTAssertThrowsError(try BoardAndBatten.layout(wall: Fixtures.plainWall(width: 20), options: BoardAndBattenOptions(columns: 8))) { e in
            XCTAssertTrue("\(e)".contains("Negative opening"))
        }
        XCTAssertThrowsError(try BoardAndBatten.layout(wall: Fixtures.plainWall(), options: BoardAndBattenOptions(columns: 0)))
        XCTAssertThrowsError(try BoardAndBatten.layout(wall: Fixtures.plainWall(), extent: TreatmentExtent(bottom: .inches(100)), options: BoardAndBattenOptions(columns: 2)))
    }

    func testWorksAroundWindow() throws {
        let wall = Fixtures.windowWall()
        let l = try BoardAndBatten.layout(wall: wall, options: BoardAndBattenOptions(columns: 6, rows: 2))
        let keepOut = wall.openings[0].keepOut()
        XCTAssertEqual(keepOut.minX.inches, 50.5, accuracy: 1e-9)
        XCTAssertEqual(keepOut.maxY.inches, 87.5, accuracy: 1e-9)
        for p in l.pieces { XCTAssertFalse(p.rect.intersects(keepOut), "\(p.id) crosses the window") }
        // Something was removed compared with the plain wall.
        let plain = try BoardAndBatten.layout(wall: Fixtures.plainWall(width: 144), options: BoardAndBattenOptions(columns: 6, rows: 2))
        XCTAssertLessThan(Fixtures.totalLength(l), Fixtures.totalLength(plain))
        // The middle rail (at 46.75") is split into a left and right piece.
        XCTAssertTrue(l.pieces.contains { $0.id == "R2a" } && l.pieces.contains { $0.id == "R2b" })
        let r2a = l.pieces.first { $0.id == "R2a" }!
        XCTAssertEqual(r2a.rect.maxX.inches, 50.5, accuracy: 1e-9)
    }

    func testDoorFromFloorHasNoCasingBelow() {
        let door = Opening(id: "D1", kind: .door, x: .verified(.inches(10)), y: .verified(.zero),
                           width: .verified(.inches(32)), height: .verified(.inches(80)), casingWidth: .inches(3.5))
        let k = door.keepOut()
        XCTAssertEqual(k.minY.inches, 0, accuracy: 1e-9)
        XCTAssertEqual(k.maxY.inches, 83.5, accuracy: 1e-9)
        XCTAssertEqual(k.width.inches, 39, accuracy: 1e-9)
    }

    func testNarrowRevealIsFlagged() throws {
        // Window keep-out starts at 50.5". With 4 columns on 144": clear = (144-12.5)/4 = 32.875,
        // battens at 0, 35.375, 70.75... B2 right edge at 37.875 -> far. Shift the window so a batten lands 1/2" away.
        var wall = Fixtures.windowWall()
        wall.openings[0].x = .verified(.inches(37.875 + 0.5 + 3.5))
        let l = try BoardAndBatten.layout(wall: wall, options: BoardAndBattenOptions(columns: 4, rows: 1))
        XCTAssertTrue(l.issues.contains { $0.code == "narrowReveal" && $0.pieceIds == ["B2"] }, "\(l.issues)")
    }

    func testOutletUnderBattenIsFlagged() throws {
        var wall = Fixtures.plainWall()
        // 6 columns: clear 17 1/12", B2 spans 19.58–22.08; O2 sits in an open field.
        wall.obstructions = [Obstruction(id: "O1", kind: .outlet, centerX: .inches(20.5), centerY: .inches(16)),
                             Obstruction(id: "O2", kind: .outlet, centerX: .inches(50), centerY: .inches(16)),
                             Obstruction(id: "O3", kind: .lightSwitch, centerX: .inches(1), centerY: .inches(48),
                                         detectedBy: .vision, confidence: 0.62, confirmed: false)]
        let l = try BoardAndBatten.layout(wall: wall, options: BoardAndBattenOptions(columns: 6, rows: 1))
        let covers = l.issues.filter { $0.code == "coversObstruction" }
        XCTAssertEqual(covers.map(\.relatedId), ["O1"])
        XCTAssertEqual(covers.first?.pieceIds, ["B2"])
        XCTAssertEqual(l.issues.filter { $0.code == "unconfirmedObstruction" }.map(\.relatedId), ["O3"])
        XCTAssertEqual(l.issues.first?.severity, .warning, "warnings sort before info")
    }

    func testReadiness() throws {
        let scanned = try BoardAndBatten.layout(wall: Fixtures.plainWall(verified: false), options: BoardAndBattenOptions(columns: 4))
        XCTAssertEqual(scanned.readiness.level, .concept)
        XCTAssertEqual(scanned.readiness.needsVerification, ["wall width", "wall height"])
        let taped = try BoardAndBatten.layout(wall: Fixtures.plainWall(), options: BoardAndBattenOptions(columns: 4))
        XCTAssertEqual(taped.readiness.level, .cutReady)
    }

    func testDeterministic() throws {
        let req = WallDesignRequest(wall: Fixtures.windowWall(), style: .boardAndBatten(BoardAndBattenOptions(targetSpacing: .inches(14), rows: 2)))
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        let a = try enc.encode(WallPanelEngine.layout(req))
        let b = try enc.encode(WallPanelEngine.layout(req))
        XCTAssertEqual(a, b)
    }

    func testAlternativesAvoidOutlets() throws {
        var wall = Fixtures.plainWall()
        wall.obstructions = [Obstruction(id: "O1", kind: .outlet, centerX: .inches(20.5), centerY: .inches(16))]
        let req = WallDesignRequest(wall: wall, style: .boardAndBatten(BoardAndBattenOptions(columns: 6, rows: 1)))
        let alts = WallPanelEngine.alternatives(req)
        XCTAssertFalse(alts.isEmpty)
        XCTAssertFalse(alts[0].layout.issues.contains { $0.code == "coversObstruction" })
        XCTAssertEqual(alts.map(\.score), alts.map(\.score).sorted())
    }
}
