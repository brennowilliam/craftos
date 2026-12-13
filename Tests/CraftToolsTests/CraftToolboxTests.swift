import XCTest
import CraftCore
import WallPanelEngine
import CutList
@testable import CraftTools

final class CraftToolboxTests: XCTestCase {
    func example(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples/\(name).json")
        return try Data(contentsOf: url)
    }

    func testDescriptorsAreValidJSON() throws {
        let data = try JSONEncoder().encode(CraftToolbox.tools)
        let arr = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        XCTAssertEqual(arr.map { $0["name"] as! String }, ["wall_layout", "wall_layout_alternatives", "cut_list", "render_elevation", "verify_measurement"])
        XCTAssertTrue(arr.allSatisfy { $0["input_schema"] is [String: Any] })
    }

    func testExamplesRunThroughEveryTool() throws {
        for name in ["accent-wall-board-and-batten", "dining-room-picture-frame"] {
            let input = try example(name)
            let layout = try JSONDecoder().decode(WallLayout.self, from: CraftToolbox.call("wall_layout", input: input))
            XCTAssertFalse(layout.pieces.isEmpty, name)
            let cl = try JSONDecoder().decode(CutListResult.self, from: CraftToolbox.call("cut_list", input: input))
            XCTAssertEqual(cl.items.reduce(0) { $0 + $1.quantity } >= layout.pieces.count, true)
            let svg = try JSONDecoder().decode(CraftToolbox.RenderOutput.self, from: CraftToolbox.call("render_elevation", input: input)).svg
            XCTAssertTrue(svg.hasPrefix("<svg") && svg.hasSuffix("</svg>"))
            let alts = try JSONSerialization.jsonObject(with: CraftToolbox.call("wall_layout_alternatives", input: input)) as! [Any]
            XCTAssertFalse(alts.isEmpty)
        }
    }

    func testScannedExampleIsConceptAndPricedExampleHasCost() throws {
        let scanned = try JSONDecoder().decode(CutListResult.self, from: CraftToolbox.call("cut_list", input: example("accent-wall-board-and-batten")))
        XCTAssertNotNil(scanned.banner)
        XCTAssertNil(scanned.totals.materialCost)
        let taped = try JSONDecoder().decode(CutListResult.self, from: CraftToolbox.call("cut_list", input: example("dining-room-picture-frame")))
        XCTAssertNil(taped.banner)
        XCTAssertNotNil(taped.totals.materialCost)
    }

    func testVerifyMeasurement() throws {
        let input = #"{"wall":{"width":{"value":"120in","source":"lidarScan"},"height":"96in"},"field":"width","value":"119 7/8in","source":"laser"}"#
        let wall = try JSONDecoder().decode(WallSpec.self, from: CraftToolbox.call("verify_measurement", input: Data(input.utf8)))
        XCTAssertEqual(wall.width.status, .verified)
        XCTAssertEqual(wall.width.source, .laser)
        XCTAssertEqual(wall.width.value.inches, 119.875, accuracy: 1e-9)
    }

    func testErrorsAreReadable() {
        XCTAssertThrowsError(try CraftToolbox.call("wall_layout", input: Data(#"{"wall":{"width":"96","height":"8ft"},"style":{"type":"boardAndBatten"}}"#.utf8))) {
            XCTAssertTrue("\($0)".contains("no unit"), "\($0)")
        }
        XCTAssertThrowsError(try CraftToolbox.call("wall_layout", input: Data(#"{"wall":{"width":"20in","height":"8ft"},"style":{"type":"boardAndBatten","options":{"columns":9}}}"#.utf8))) {
            XCTAssertTrue("\($0)".contains("Negative opening"), "\($0)")
        }
        XCTAssertThrowsError(try CraftToolbox.call("nope", input: Data()))
    }
}
