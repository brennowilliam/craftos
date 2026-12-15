import XCTest
import CraftCore
@testable import WallPanelEngine

final class PictureFrameTests: XCTestCase {
    let wainscot = TreatmentExtent(bottom: .inches(5.5), top: .inches(36))

    func testPlainWallEvenFrames() throws {
        // Region 120 x 30.5, margin 4 -> inner 112 x 22.5. n = round((112+4)/(30+4)) = 3; frame width (112-8)/3.
        let l = try PictureFrame.layout(wall: Fixtures.plainWall(), extent: wainscot, options: PictureFrameOptions())
        XCTAssertEqual(l.summary.frameCount, 3)
        XCTAssertEqual(l.pieces.count, 12)
        let fw = (112.0 - 8) / 3
        XCTAssertEqual(l.summary.clearColumnWidth!.inches, fw, accuracy: 1e-9)
        XCTAssertEqual(Fixtures.totalLength(l), 3 * 2 * (fw + 22.5), accuracy: 1e-6)
        XCTAssertTrue(l.pieces.allSatisfy { $0.startCut == .miter45 && $0.endCut == .miter45 })
        let f1 = l.pieces.first { $0.id == "F1-B" }!
        XCTAssertEqual(f1.rect.minX.inches, 4, accuracy: 1e-9)
        XCTAssertEqual(f1.rect.minY.inches, 9.5, accuracy: 1e-9)
    }

    func testTwoRows() throws {
        let l = try PictureFrame.layout(wall: Fixtures.plainWall(), extent: TreatmentExtent(bottom: .inches(5.5), top: .inches(60)),
                                        options: PictureFrameOptions(rows: 2))
        XCTAssertEqual(l.summary.frameCount, 6)
    }

    func testBaysAroundWindow() throws {
        // Window keep-out x 50.5–93.5, from 32.5" up; wainscot top at 36" -> under-window bay is 5.5–32.5.
        let l = try PictureFrame.layout(wall: Fixtures.windowWall(), extent: wainscot, options: PictureFrameOptions())
        let keepOut = l.keepOuts[0]
        for p in l.pieces { XCTAssertFalse(p.rect.intersects(keepOut), "\(p.id) crosses the window") }
        let frames = Dictionary(grouping: l.pieces, by: { $0.groupId! }).mapValues { ps -> Rect in
            let b = ps.first { $0.role == .frameBottom }!, lft = ps.first { $0.role == .frameLeft }!
            return Rect(x: b.rect.minX, y: b.rect.minY, width: b.rect.width, height: lft.rect.height)
        }
        // A short frame sits under the window, inset half a margin from the casing line.
        let under = frames.values.filter { $0.minX > keepOut.minX && $0.maxX < keepOut.maxX }
        XCTAssertEqual(under.count, 1)
        XCTAssertEqual(under[0].minX.inches, 50.5 + 2, accuracy: 1e-9)
        XCTAssertEqual(under[0].maxY.inches, 32.5 - 4, accuracy: 1e-9)
        // Frames left of the window end half a margin before it, so neighbours are one margin apart.
        let leftOfWindow = frames.values.filter { $0.maxX <= keepOut.minX }.max { $0.maxX < $1.maxX }!
        XCTAssertEqual((under[0].minX - leftOfWindow.maxX).inches, 4, accuracy: 1e-9)
    }

    func testBaySkippedWhenTooSmall() throws {
        // Window sill at 12": only 7" below its casing, minus margins leaves no room.
        var wall = Fixtures.windowWall()
        wall.openings[0].y = .verified(.inches(16))
        let l = try PictureFrame.layout(wall: wall, extent: wainscot, options: PictureFrameOptions())
        XCTAssertTrue(l.issues.contains { $0.code == "baySkipped" })
    }

    func testOutletUnderMolding() throws {
        var wall = Fixtures.plainWall()
        // Bottom molding of the first frame spans y 9.5–10.875; an outlet centered at 12" with 4.5" plate covers 9.75–14.25.
        wall.obstructions = [Obstruction(id: "O1", kind: .outlet, centerX: .inches(20), centerY: .inches(12))]
        let l = try PictureFrame.layout(wall: wall, extent: wainscot, options: PictureFrameOptions())
        XCTAssertEqual(l.issues.first { $0.code == "coversObstruction" }?.pieceIds, ["F1-B"])
    }

    func testStyleJSON() throws {
        let json = #"{"wall":{"width":"10ft","height":"8ft"},"extent":{"bottom":"5.5in","top":"36in"},"style":{"type":"pictureFrame","options":{"profile":"1x2","margin":"3in"}}}"#
        let req = try JSONDecoder().decode(WallDesignRequest.self, from: Data(json.utf8))
        guard case .pictureFrame(let o) = req.style else { return XCTFail() }
        XCTAssertEqual(o.profile.id, "1x2")
        XCTAssertEqual(o.margin.inches, 3, accuracy: 1e-9)
        XCTAssertEqual(o.rows, 1)
        let l = try WallPanelEngine.layout(req)
        XCTAssertEqual(l.readiness.level, .concept)
    }
}
