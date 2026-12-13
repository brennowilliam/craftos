import XCTest
import CraftCore
import WallPanelEngine
@testable import CutList

final class CutListTests: XCTestCase {
    func wall(_ w: Double, _ h: Double = 96, verified: Bool = true) -> WallSpec {
        WallSpec(width: verified ? .verified(.inches(w)) : .scanned(.inches(w)),
                 height: verified ? .verified(.inches(h)) : .scanned(.inches(h)))
    }

    func testGroupsIdenticalCuts() throws {
        // 120 x 96, 4 columns x 3 rows: 4 rails of 120", 15 battens of 28 2/3" (rounds to 28 11/16").
        let l = try BoardAndBatten.layout(wall: wall(120), options: BoardAndBattenOptions(columns: 4, rows: 3))
        let cl = CutListBuilder.build(l)
        XCTAssertEqual(cl.items.count, 2)
        XCTAssertEqual(cl.items[0].label, "A")
        XCTAssertEqual(cl.items[0].quantity, 4)
        XCTAssertEqual(cl.items[0].lengthText, "120\"")
        XCTAssertEqual(cl.items[1].quantity, 15)
        XCTAssertEqual(cl.items[1].lengthText, "28 11/16\"")
        XCTAssertEqual(cl.items.reduce(0) { $0 + $1.quantity }, l.pieces.count)
        XCTAssertNil(cl.banner)
    }

    func testBoardsNeverOverfill() throws {
        let l = try BoardAndBatten.layout(wall: wall(144), options: BoardAndBattenOptions(targetSpacing: .inches(12), rows: 3))
        let opts = CutListOptions()
        let cl = CutListBuilder.build(l, options: opts)
        for b in cl.boards { XCTAssertLessThanOrEqual(b.used.millimeters, b.stockLength.millimeters + 1e-6) }
        let cutsOnBoards = cl.boards.reduce(0) { $0 + $1.cuts.count }
        XCTAssertEqual(cutsOnBoards, cl.items.reduce(0) { $0 + $1.quantity })
        // Packing is at least as good as one board per 16' of material.
        let minBoards = Int((cl.totals.installedLength.inches / 192).rounded(.up))
        XCTAssertGreaterThanOrEqual(cl.boards.count, minBoards)
        XCTAssertLessThan(cl.totals.wastePercent, 25)
    }

    func testKerfIsCounted() {
        // Two 48" cuts fit an 8' board only without kerf.
        let stock = [StockOption(profileId: "p", length: .inches(96))]
        let packed = StockPacker.pack([("A", .inches(48)), ("A", .inches(48))], stock: stock, kerf: .inches(0.125))
        XCTAssertEqual(packed.count, 2)
        let tight = StockPacker.pack([("A", .inches(47.9)), ("A", .inches(47.9))], stock: stock, kerf: .inches(0.125))
        XCTAssertEqual(tight.count, 1)
    }

    func testBoardsDownsizeToShortestStock() {
        let stock = [8.0, 12, 16].map { StockOption(profileId: "p", length: .feet($0)) }
        let packed = StockPacker.pack([("A", .inches(30))], stock: stock, kerf: .inches(0.125))
        XCTAssertEqual(packed.first?.stock.length, .feet(8))
    }

    func testCheapestStockWhenPriced() {
        // 12' costs less per board than... a 16' that holds the same cut; buy the cheapest that fits.
        let stock = [StockOption(profileId: "p", length: .feet(12), unitPrice: 14), StockOption(profileId: "p", length: .feet(16), unitPrice: 12)]
        let packed = StockPacker.pack([("A", .inches(100))], stock: stock, kerf: .inches(0.125))
        XCTAssertEqual(packed.first?.stock.length, .feet(16))
    }

    func testLongRailIsSplitOverBattens() throws {
        // 20' wall: rails are 240", longer than 16' stock. Joints must land on batten centerlines.
        let l = try BoardAndBatten.layout(wall: wall(240), options: BoardAndBattenOptions(columns: 10, rows: 1))
        let cl = CutListBuilder.build(l)
        let battenCenters = l.pieces.filter { $0.role == .batten }.map { $0.rect.midX.inches }
        XCTAssertFalse(cl.notes.isEmpty)
        let rails = l.pieces.filter { $0.role == .rail }
        for rail in rails {
            let joints = CutListBuilder.jointPositions(for: rail, in: l, maxStock: .feet(16) - .inches(0.125))
            XCTAssertFalse(joints.isEmpty)
            for j in joints { XCTAssertTrue(battenCenters.contains { abs($0 - j.inches) < 1e-6 }, "joint at \(j.inches) not on a batten") }
        }
        let railCuts = cl.items.filter { $0.roles.contains(.rail) }
        let railTotal = railCuts.reduce(0.0) { $0 + $1.length.inches * Double($1.quantity) }
        XCTAssertEqual(railTotal, 480, accuracy: 0.1)
        XCTAssertTrue(railCuts.allSatisfy { $0.length <= .feet(16) })
        XCTAssertTrue(railCuts.contains { $0.startCut == .miter45 || $0.endCut == .miter45 })
    }

    func testConceptBannerWhenUnverified() throws {
        let l = try BoardAndBatten.layout(wall: wall(120, verified: false), options: BoardAndBattenOptions(columns: 4))
        let cl = CutListBuilder.build(l)
        XCTAssertEqual(cl.readiness.level, .concept)
        XCTAssertTrue(cl.banner?.contains("DO NOT CUT") ?? false)
    }

    func testMaterialCostOnlyWithPrices() throws {
        let l = try PictureFrame.layout(wall: wall(120), extent: TreatmentExtent(bottom: .inches(5.5), top: .inches(36)),
                                        options: PictureFrameOptions())
        let unpriced = CutListBuilder.build(l)
        XCTAssertNil(unpriced.totals.materialCost)
        let priced = CutListBuilder.build(l, options: CutListOptions(stock: [
            StockOption(profileId: "panel-molding-1.375", length: .feet(8), unitPrice: 9.98)]))
        let line = try XCTUnwrap(priced.materials.first)
        XCTAssertEqual(line.stockLength, .feet(8))
        XCTAssertGreaterThanOrEqual(line.spares, 1)
        XCTAssertEqual(priced.totals.materialCost!, 9.98 * Double(line.quantity), accuracy: 0.001)
    }

    func testMiterAllowanceAddsToConsumption() throws {
        let l = try PictureFrame.layout(wall: wall(120), extent: TreatmentExtent(bottom: .inches(5.5), top: .inches(36)),
                                        options: PictureFrameOptions())
        let withAllowance = CutListBuilder.build(l)
        let without = CutListBuilder.build(l, options: CutListOptions(miterAllowance: .zero))
        let usedA = withAllowance.boards.reduce(0.0) { $0 + $1.used.inches }
        let usedB = without.boards.reduce(0.0) { $0 + $1.used.inches }
        XCTAssertEqual(usedA - usedB, 12 * 1.375, accuracy: 1e-6)
    }
}
