import XCTest
@testable import CraftCore

final class LengthTests: XCTestCase {
    func testParsingUnits() throws {
        XCTAssertEqual(try Length(parsing: "96in").inches, 96, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "96\"").inches, 96, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "8'").inches, 96, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "8ft").inches, 96, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "8' 2 1/2\"").inches, 98.5, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "8ft 2.5in").inches, 98.5, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "8' 6").inches, 102, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "23 7/16\"").inches, 23.4375, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "7/16 in").inches, 0.4375, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "2438mm").millimeters, 2438, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "243.8 cm").millimeters, 2438, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "2.4m").millimeters, 2400, accuracy: 1e-9)
        XCTAssertEqual(try Length(parsing: "8’ 2 1/2”").inches, 98.5, accuracy: 1e-9)
    }

    func testBareNumberStringIsRejected() {
        XCTAssertThrowsError(try Length(parsing: "96")) { error in
            XCTAssertEqual(error as? LengthParseError, .missingUnit("96"))
        }
        XCTAssertThrowsError(try Length(parsing: ""))
        XCTAssertThrowsError(try Length(parsing: "abc in"))
    }

    func testFormatting() {
        XCTAssertEqual(Length.inches(23.4375).formattedInches(), "23 7/16\"")
        XCTAssertEqual(Length.inches(0.5).formattedInches(), "1/2\"")
        XCTAssertEqual(Length.inches(12).formattedInches(), "12\"")
        XCTAssertEqual(Length.inches(98.5).formattedFeetInches(), "8' 2 1/2\"")
        XCTAssertEqual(Length.inches(96).formattedFeetInches(), "8' 0\"")
        XCTAssertEqual(Length.inches(11.95).formattedInches(), "11 15/16\"")
        // Rounds up across a whole inch and a foot.
        XCTAssertEqual(Length.inches(11.99).formattedFeetInches(), "1' 0\"")
    }

    func testRounding() {
        XCTAssertEqual(Length.inches(26.88).roundedToInchFraction().inches, 26.875, accuracy: 1e-9)
        XCTAssertEqual(Length.inches(26.93).flooredToInchFraction().inches, 26.875, accuracy: 1e-9)
    }

    func testCodable() throws {
        let decoded = try JSONDecoder().decode([Length].self, from: Data(#"[25.4, "1in", "1 ft"]"#.utf8))
        for (d, e) in zip(decoded, [1.0, 1, 12]) { XCTAssertEqual(d.inches, e, accuracy: 1e-9) }
        let encoded = String(data: try JSONEncoder().encode(Length.inches(1)), encoding: .utf8)
        XCTAssertEqual(encoded, "25.4")
        XCTAssertThrowsError(try JSONDecoder().decode([Length].self, from: Data(#"["96"]"#.utf8)))
    }
}

final class GeometryTests: XCTestCase {
    func testIntervalSubtracting() {
        let i = Interval(.inches(0), .inches(100))
        let parts = i.subtracting([Interval(.inches(20), .inches(30)), Interval(.inches(90), .inches(120))])
        XCTAssertEqual(parts.map { $0.lower.inches }, [0, 30])
        XCTAssertEqual(parts.map { $0.upper.inches }, [20, 90])
        XCTAssertEqual(i.subtracting([Interval(.inches(-5), .inches(105))]), [])
    }

    func testTouchingRectsDoNotIntersect() {
        let a = Rect(x: .zero, y: .zero, width: .inches(10), height: .inches(10))
        let b = Rect(x: .inches(10), y: .zero, width: .inches(10), height: .inches(10))
        XCTAssertFalse(a.intersects(b))
        XCTAssertTrue(a.intersects(Rect(x: .inches(9), y: .inches(9), width: .inches(2), height: .inches(2))))
    }
}

final class MeasuredTests: XCTestCase {
    func testBareLengthDecodesAsUnverifiedManual() throws {
        let m = try JSONDecoder().decode(Measured.self, from: Data(#""120in""#.utf8))
        XCTAssertEqual(m.value.inches, 120, accuracy: 1e-9)
        XCTAssertEqual(m.source, .manual)
        XCTAssertEqual(m.status, .unverified)
    }

    func testObjectForm() throws {
        let m = try JSONDecoder().decode(Measured.self, from: Data(#"{"value":"120in","source":"laser","status":"verified"}"#.utf8))
        XCTAssertEqual(m.source, .laser)
        XCTAssertEqual(m.uncertainty, .mm(2))
        XCTAssertTrue(m.isCutGrade(tolerance: .inches(1.0 / 8)))
    }

    func testLidarIsNeverCutGradeUntilVerifiedPrecisely() {
        let scan = Measured.scanned(.inches(120))
        XCTAssertFalse(scan.isCutGrade(tolerance: .inches(1.0 / 8)))
        // Even if someone marks a scan as verified, its uncertainty is too large to cut from.
        var forced = scan; forced.status = .verified
        XCTAssertFalse(forced.isCutGrade(tolerance: .inches(1.0 / 8)))
        let taped = scan.verifying(with: .inches(119.875), source: .tape)
        XCTAssertTrue(taped.isCutGrade(tolerance: .inches(1.0 / 8)))
        XCTAssertNotNil(taped.note)
    }
}
