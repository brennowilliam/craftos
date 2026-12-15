import Foundation

/// Where a dimension came from.
public enum MeasurementSource: String, Codable, Sendable, CaseIterable {
    case lidarScan   // RoomPlan / ARKit scene reconstruction
    case arTap       // two taps on detected planes in AR
    case laser       // Bluetooth or read-off laser distance meter
    case tape        // tape measure, entered by hand
    case manual      // typed in, origin unknown
    case derived     // computed from other measurements
    case assumed     // a default the user has not checked

    /// Typical 1-sigma-ish uncertainty when the caller doesn't supply one.
    /// Phone LiDAR is room-scale accurate, not cut accurate (see research notes).
    public var defaultUncertainty: Length? {
        switch self {
        case .lidarScan: return .mm(25)
        case .arTap: return .mm(15)
        case .laser: return .mm(2)
        case .tape: return .inches(1.0 / 16)
        case .manual: return .mm(3)
        case .derived, .assumed: return nil
        }
    }
}

public enum VerificationStatus: String, Codable, Sendable {
    case unverified
    case verified
}

/// A dimension with provenance: value, source, uncertainty and whether a person has verified it.
///
/// JSON: either a bare length (`"96in"` or `2438.4`), which is read as an unverified manual entry,
/// or an object `{"value": "96in", "source": "tape", "status": "verified"}`.
public struct Measured: Hashable, Sendable {
    public var value: Length
    public var source: MeasurementSource
    public var uncertainty: Length?
    public var status: VerificationStatus
    public var note: String?
    public var capturedAt: Date?

    public init(_ value: Length,
                source: MeasurementSource = .manual,
                uncertainty: Length? = nil,
                status: VerificationStatus = .unverified,
                note: String? = nil,
                capturedAt: Date? = nil) {
        self.value = value
        self.source = source
        self.uncertainty = uncertainty ?? source.defaultUncertainty
        self.status = status
        self.note = note
        self.capturedAt = capturedAt
    }

    public static func verified(_ value: Length, by source: MeasurementSource = .tape) -> Measured {
        Measured(value, source: source, status: .verified)
    }

    public static func scanned(_ value: Length) -> Measured {
        Measured(value, source: .lidarScan)
    }

    /// True when this value may be used to cut material within `tolerance`.
    public func isCutGrade(tolerance: Length) -> Bool {
        guard status == .verified else { return false }
        guard let u = uncertainty else { return source != .assumed }
        return u <= tolerance
    }

    /// Returns a copy marked as verified with a new value (keeps the old value in the note).
    public func verifying(with newValue: Length, source: MeasurementSource) -> Measured {
        var m = Measured(newValue, source: source, status: .verified, capturedAt: Date())
        if !newValue.isApproximately(value, tolerance: .mm(0.5)) {
            m.note = "Replaced \(self.source.rawValue) value \(value.formattedInches())"
        }
        return m
    }
}

extension Measured: Codable {
    enum CodingKeys: String, CodingKey { case value, source, uncertainty, status, note, capturedAt }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer() {
            if single.decodeNil() == false, (try? single.decode(Double.self)) != nil || (try? single.decode(String.self)) != nil {
                // Bare length: let its own error (e.g. a missing unit) surface.
                self.init(try single.decode(Length.self))
                return
            }
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let source = try c.decodeIfPresent(MeasurementSource.self, forKey: .source) ?? .manual
        self.init(
            try c.decode(Length.self, forKey: .value),
            source: source,
            uncertainty: try c.decodeIfPresent(Length.self, forKey: .uncertainty),
            status: try c.decodeIfPresent(VerificationStatus.self, forKey: .status) ?? .unverified,
            note: try c.decodeIfPresent(String.self, forKey: .note),
            capturedAt: try c.decodeIfPresent(Date.self, forKey: .capturedAt))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(value, forKey: .value)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(uncertainty, forKey: .uncertainty)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encodeIfPresent(capturedAt, forKey: .capturedAt)
    }
}
