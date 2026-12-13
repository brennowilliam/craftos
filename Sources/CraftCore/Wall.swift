import Foundation

/// One flat wall, as captured by a scan, typed in, or both.
/// Coordinates: origin at the bottom-left corner at floor level, facing the wall.
public struct WallSpec: Hashable, Codable, Sendable {
    public var id: String
    public var name: String?
    public var width: Measured
    public var height: Measured
    public var openings: [Opening]
    public var obstructions: [Obstruction]

    public init(id: String = "wall-1", name: String? = nil, width: Measured, height: Measured,
                openings: [Opening] = [], obstructions: [Obstruction] = []) {
        self.id = id; self.name = name; self.width = width; self.height = height
        self.openings = openings; self.obstructions = obstructions
    }

    enum CodingKeys: String, CodingKey { case id, name, width, height, openings, obstructions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "wall-1"
        name = try c.decodeIfPresent(String.self, forKey: .name)
        width = try c.decode(Measured.self, forKey: .width)
        height = try c.decode(Measured.self, forKey: .height)
        openings = try c.decodeIfPresent([Opening].self, forKey: .openings) ?? []
        obstructions = try c.decodeIfPresent([Obstruction].self, forKey: .obstructions) ?? []
    }

    public var bounds: Rect { Rect(x: .zero, y: .zero, width: width.value, height: height.value) }

    /// Every dimension that decides where material is cut, with a readable name.
    public var criticalMeasurements: [(name: String, measurement: Measured)] {
        var out: [(String, Measured)] = [("wall width", width), ("wall height", height)]
        for o in openings {
            let label = o.name ?? "\(o.kind.rawValue) \(o.id)"
            out.append(("\(label) left edge", o.x))
            out.append(("\(label) bottom", o.y))
            out.append(("\(label) width", o.width))
            out.append(("\(label) height", o.height))
        }
        return out
    }
}

/// A door, window or open passage cut into the wall. Treatment never crosses it.
public struct Opening: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case door, window, opening }

    public var id: String
    public var name: String?
    public var kind: Kind
    /// Left edge of the rough/visible opening (not including casing), from the wall's left corner.
    public var x: Measured
    /// Bottom of the opening from the floor (0 for doors; sill height for windows).
    public var y: Measured
    public var width: Measured
    public var height: Measured
    /// Existing casing width around the opening. Treatment stops at the casing's outer edge.
    public var casingWidth: Length

    public init(id: String, name: String? = nil, kind: Kind, x: Measured, y: Measured,
                width: Measured, height: Measured, casingWidth: Length = .zero) {
        self.id = id; self.name = name; self.kind = kind; self.x = x; self.y = y
        self.width = width; self.height = height; self.casingWidth = casingWidth
    }

    enum CodingKeys: String, CodingKey { case id, name, kind, x, y, width, height, casingWidth }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        kind = try c.decode(Kind.self, forKey: .kind)
        x = try c.decode(Measured.self, forKey: .x)
        y = try c.decodeIfPresent(Measured.self, forKey: .y) ?? Measured(.zero, source: .assumed)
        width = try c.decode(Measured.self, forKey: .width)
        height = try c.decode(Measured.self, forKey: .height)
        casingWidth = try c.decodeIfPresent(Length.self, forKey: .casingWidth) ?? .zero
    }

    public var rect: Rect { Rect(x: x.value, y: y.value, width: width.value, height: height.value) }

    /// The area the treatment must keep clear of: the opening plus casing on every side
    /// (no casing below an opening that starts at the floor).
    public func keepOut(clearance: Length = .zero) -> Rect {
        let pad = casingWidth + clearance
        let bottom = y.value.millimeters <= Length.epsilon ? Length.zero : pad
        return rect.expanded(left: pad, right: pad, bottom: bottom, top: pad)
    }
}

/// Something mounted on the wall that trim should not cover: outlets, switches, vents.
public struct Obstruction: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case outlet, lightSwitch, vent, thermostat, other }
    public enum DetectionSource: String, Codable, Sendable { case vision, manual, scan }

    public var id: String
    public var kind: Kind
    /// Center of the cover plate in wall coordinates.
    public var centerX: Length
    public var centerY: Length
    public var width: Length
    public var height: Length
    public var detectedBy: DetectionSource
    /// Detector confidence 0...1 (nil for manual entries).
    public var confidence: Double?
    /// True once the user has confirmed the detection with a tap.
    public var confirmed: Bool

    /// Standard single-gang wall plate, 2 3/4" x 4 1/2".
    public static let singleGangPlate = (width: Length.inches(2.75), height: Length.inches(4.5))

    public init(id: String, kind: Kind, centerX: Length, centerY: Length,
                width: Length = Obstruction.singleGangPlate.width,
                height: Length = Obstruction.singleGangPlate.height,
                detectedBy: DetectionSource = .manual, confidence: Double? = nil, confirmed: Bool = true) {
        self.id = id; self.kind = kind; self.centerX = centerX; self.centerY = centerY
        self.width = width; self.height = height; self.detectedBy = detectedBy
        self.confidence = confidence; self.confirmed = confirmed
    }

    enum CodingKeys: String, CodingKey { case id, kind, centerX, centerY, width, height, detectedBy, confidence, confirmed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .outlet
        centerX = try c.decode(Length.self, forKey: .centerX)
        centerY = try c.decode(Length.self, forKey: .centerY)
        width = try c.decodeIfPresent(Length.self, forKey: .width) ?? Obstruction.singleGangPlate.width
        height = try c.decodeIfPresent(Length.self, forKey: .height) ?? Obstruction.singleGangPlate.height
        detectedBy = try c.decodeIfPresent(DetectionSource.self, forKey: .detectedBy) ?? .manual
        confidence = try c.decodeIfPresent(Double.self, forKey: .confidence)
        confirmed = try c.decodeIfPresent(Bool.self, forKey: .confirmed) ?? (detectedBy == .manual)
    }

    public var rect: Rect {
        Rect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }
}

/// A trim or molding profile: the face width you see and the thickness off the wall.
public struct TrimProfile: Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var faceWidth: Length
    public var thickness: Length

    public init(id: String, name: String, faceWidth: Length, thickness: Length) {
        self.id = id; self.name = name; self.faceWidth = faceWidth; self.thickness = thickness
    }

    enum CodingKeys: String, CodingKey { case id, name, faceWidth, thickness }

    /// Accepts a preset id (`"1x3"`) or a full object.
    public init(from decoder: Decoder) throws {
        if let presetId = try? decoder.singleValueContainer().decode(String.self) {
            guard let p = TrimProfile.presets.first(where: { $0.id == presetId }) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                    debugDescription: "Unknown trim profile \"\(presetId)\". Presets: \(TrimProfile.presets.map(\.id).joined(separator: ", "))"))
            }
            self = p
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let faceWidth = try c.decode(Length.self, forKey: .faceWidth)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "trim-\(faceWidth.formattedInches())"
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "\(faceWidth.formattedInches()) trim"
        self.faceWidth = faceWidth
        thickness = try c.decodeIfPresent(Length.self, forKey: .thickness) ?? .inches(0.75)
    }

    public static let presets: [TrimProfile] = [.oneByTwo, .oneByThree, .oneByFour, .oneBySix, .panelMolding]

    /// Nominal 1x2 primed board (actual 1 1/2" x 3/4").
    public static let oneByTwo = TrimProfile(id: "1x2", name: "1x2 primed board", faceWidth: .inches(1.5), thickness: .inches(0.75))
    /// Nominal 1x6 primed board (actual 5 1/2" x 3/4"). A common wainscot cap rail.
    public static let oneBySix = TrimProfile(id: "1x6", name: "1x6 primed board", faceWidth: .inches(5.5), thickness: .inches(0.75))
    /// Nominal 1x3 primed board (actual 2 1/2" x 3/4"). A common batten.
    public static let oneByThree = TrimProfile(id: "1x3", name: "1x3 primed board", faceWidth: .inches(2.5), thickness: .inches(0.75))
    /// Nominal 1x4 primed board (actual 3 1/2" x 3/4"). A common top rail.
    public static let oneByFour = TrimProfile(id: "1x4", name: "1x4 primed board", faceWidth: .inches(3.5), thickness: .inches(0.75))
    /// Small panel molding for picture frames.
    public static let panelMolding = TrimProfile(id: "panel-molding-1.375", name: "1 3/8\" panel molding", faceWidth: .inches(1.375), thickness: .inches(0.5))
}
