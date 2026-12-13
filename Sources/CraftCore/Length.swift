import Foundation

/// A length, stored in millimeters.
///
/// JSON form: a number is millimeters (`2438.4`); a string carries its unit
/// (`"96in"`, `"8' 2 1/2\""`, `"23 7/16\""`, `"2438mm"`, `"243.8cm"`, `"2.4384m"`).
/// A string without a unit is rejected, so inches and millimeters are never confused.
public struct Length: Hashable, Comparable, Sendable {
    public var millimeters: Double

    public init(millimeters: Double) { self.millimeters = millimeters }

    public static let zero = Length(millimeters: 0)
    public static let millimetersPerInch = 25.4

    public static func mm(_ v: Double) -> Length { Length(millimeters: v) }
    public static func cm(_ v: Double) -> Length { Length(millimeters: v * 10) }
    public static func meters(_ v: Double) -> Length { Length(millimeters: v * 1000) }
    public static func inches(_ v: Double) -> Length { Length(millimeters: v * millimetersPerInch) }
    public static func feet(_ v: Double) -> Length { Length(millimeters: v * 12 * millimetersPerInch) }

    public var inches: Double { millimeters / Length.millimetersPerInch }
    public var feet: Double { inches / 12 }
    public var meters: Double { millimeters / 1000 }

    public static func < (a: Length, b: Length) -> Bool { a.millimeters < b.millimeters }
    public static func + (a: Length, b: Length) -> Length { Length(millimeters: a.millimeters + b.millimeters) }
    public static func - (a: Length, b: Length) -> Length { Length(millimeters: a.millimeters - b.millimeters) }
    public static func * (a: Length, k: Double) -> Length { Length(millimeters: a.millimeters * k) }
    public static func * (k: Double, a: Length) -> Length { Length(millimeters: a.millimeters * k) }
    public static func / (a: Length, k: Double) -> Length { Length(millimeters: a.millimeters / k) }
    public static func / (a: Length, b: Length) -> Double { a.millimeters / b.millimeters }
    public static prefix func - (a: Length) -> Length { Length(millimeters: -a.millimeters) }
    public static func += (a: inout Length, b: Length) { a = a + b }
    public static func -= (a: inout Length, b: Length) { a = a - b }

    public var magnitude: Length { Length(millimeters: abs(millimeters)) }

    /// Geometry comparisons use a tolerance of 0.01 mm to absorb floating point noise.
    public static let epsilon = 0.01

    public func isApproximately(_ other: Length, tolerance: Length = .mm(Length.epsilon)) -> Bool {
        abs(millimeters - other.millimeters) <= tolerance.millimeters
    }

    /// Rounds to the nearest 1/`denominator` inch (default 1/16").
    public func roundedToInchFraction(_ denominator: Int = 16) -> Length {
        let d = Double(denominator)
        return .inches((inches * d).rounded() / d)
    }

    /// Rounds down to the nearest 1/`denominator` inch. Use for cut lengths that must not run long.
    public func flooredToInchFraction(_ denominator: Int = 16) -> Length {
        let d = Double(denominator)
        return .inches((inches * d + 1e-6).rounded(.down) / d)
    }
}

// MARK: - Formatting

extension Length {
    /// Inches with a reduced fraction, e.g. `23 7/16"`. Rounds to the nearest 1/`denominator`.
    public func formattedInches(denominator: Int = 16) -> String {
        let negative = millimeters < 0
        let total = Int((abs(inches) * Double(denominator)).rounded())
        let whole = total / denominator
        let (num, den) = Length.reduce(total % denominator, denominator)
        var s: String
        if num == 0 { s = "\(whole)\"" }
        else if whole == 0 { s = "\(num)/\(den)\"" }
        else { s = "\(whole) \(num)/\(den)\"" }
        if negative && total != 0 { s = "-" + s }
        return s
    }

    /// Feet and inches, e.g. `8' 2 1/2"`. Lengths under a foot are shown in inches only.
    public func formattedFeetInches(denominator: Int = 16) -> String {
        let negative = millimeters < 0
        let total = Int((abs(inches) * Double(denominator)).rounded())
        let perFoot = 12 * denominator
        let feet = total / perFoot
        let rest = Length.inches(Double(total % perFoot) / Double(denominator))
        let sign = negative && total != 0 ? "-" : ""
        if feet == 0 { return sign + rest.formattedInches(denominator: denominator) }
        return "\(sign)\(feet)' \(rest.formattedInches(denominator: denominator))"
    }

    public func formattedMetric() -> String {
        String(format: "%.0f mm", millimeters)
    }

    static func reduce(_ n: Int, _ d: Int) -> (Int, Int) {
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        let g = max(gcd(n, d), 1)
        return (n / g, d / g)
    }
}

extension Length: CustomStringConvertible {
    public var description: String { formattedFeetInches() }
}

// MARK: - Parsing

public enum LengthParseError: Error, CustomStringConvertible, Equatable {
    case empty
    case missingUnit(String)
    case invalid(String)

    public var description: String {
        switch self {
        case .empty: return "Empty length."
        case .missingUnit(let s): return "Length \"\(s)\" has no unit. Use mm, cm, m, in, \" or ft/'."
        case .invalid(let s): return "Could not read length \"\(s)\"."
        }
    }
}

extension Length {
    /// Parses `"96in"`, `"96\""`, `"8ft"`, `"8'"`, `"8' 2 1/2\""`, `"8ft 2.5in"`, `"23 7/16\""`,
    /// `"7/16in"`, `"2438mm"`, `"243.8 cm"`, `"2.4 m"`.
    public init(parsing raw: String) throws {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        s = s.replacingOccurrences(of: "”", with: "\"").replacingOccurrences(of: "″", with: "\"")
            .replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "′", with: "'")
            .replacingOccurrences(of: "-", with: " ")
        guard !s.isEmpty else { throw LengthParseError.empty }

        for (suffix, factor) in [("mm", 1.0), ("cm", 10.0), ("m", 1000.0)] where s.hasSuffix(suffix) {
            let num = s.dropLast(suffix.count).trimmingCharacters(in: .whitespaces)
            guard let v = Double(num) else { throw LengthParseError.invalid(raw) }
            self = .mm(v * factor)
            return
        }

        // Imperial: optional feet part, optional inches part.
        var feet = 0.0
        var rest = s
        let feetMarkers = ["feet", "foot", "ft", "'"]
        if let marker = feetMarkers.first(where: { rest.contains($0) }), let r = rest.range(of: marker) {
            let num = rest[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
            guard let v = Double(num) else { throw LengthParseError.invalid(raw) }
            feet = v
            rest = String(rest[r.upperBound...])
        }
        rest = rest.trimmingCharacters(in: .whitespaces)
        var hasInchMarker = false
        for marker in ["inches", "inch", "in", "\""] where rest.hasSuffix(marker) {
            rest = String(rest.dropLast(marker.count)).trimmingCharacters(in: .whitespaces)
            hasInchMarker = true
            break
        }
        if rest.isEmpty {
            guard feet != 0 || hasInchMarker || s.contains("'") || s.contains("ft") else {
                throw LengthParseError.invalid(raw)
            }
            self = .feet(feet)
            return
        }
        // Inches after feet may omit the marker: 8' 6
        guard hasInchMarker || feet != 0 || s.contains("'") || s.contains("ft") else {
            throw LengthParseError.missingUnit(raw)
        }
        guard let inches = Length.parseMixedNumber(rest) else { throw LengthParseError.invalid(raw) }
        self = .inches(feet * 12 + inches)
    }

    /// `"23"`, `"23.5"`, `"7/16"`, `"23 7/16"`.
    static func parseMixedNumber(_ s: String) -> Double? {
        let parts = s.split(separator: " ").map(String.init)
        func frac(_ p: String) -> Double? {
            let f = p.split(separator: "/")
            guard f.count == 2, let n = Double(f[0]), let d = Double(f[1]), d != 0 else { return nil }
            return n / d
        }
        switch parts.count {
        case 1: return Double(parts[0]) ?? frac(parts[0])
        case 2:
            guard let w = Double(parts[0]), let f = frac(parts[1]) else { return nil }
            return w + f
        default: return nil
        }
    }
}

extension Length: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Double.self) {
            self = .mm(v)
        } else {
            let s = try c.decode(String.self)
            do { self = try Length(parsing: s) } catch {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "\(error)")
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        // Round to 0.001 mm so JSON output is stable and readable.
        try c.encode((millimeters * 1000).rounded() / 1000)
    }
}
