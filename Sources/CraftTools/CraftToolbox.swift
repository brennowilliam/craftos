import Foundation
import CraftCore
import WallPanelEngine
import CutList
import CraftRender

/// A tool an agent can call: name, description and JSON Schema for its input.
/// Shaped to drop into an LLM tool-use API (name / description / input_schema).
public struct ToolDescriptor: Hashable, Codable, Sendable {
    public var name: String
    public var description: String
    public var inputSchema: JSONValue

    enum CodingKeys: String, CodingKey { case name, description, inputSchema = "input_schema" }
}

public enum ToolError: Error, CustomStringConvertible {
    case unknownTool(String)
    case badInput(String)
    case failed(String)

    public var description: String {
        switch self {
        case .unknownTool(let n): return "Unknown tool \(n)."
        case .badInput(let s): return "Bad input: \(s)"
        case .failed(let s): return s
        }
    }
}

/// The CraftOS building blocks exposed as deterministic, JSON-in/JSON-out tools.
/// The agent proposes; these tools compute. Nothing here guesses a dimension or a price.
public enum CraftToolbox {

    // MARK: Schemas

    static let length: JSONValue = [
        "description": "A length. Number = millimeters. String must carry a unit: \"96in\", \"8' 2 1/2\\\"\", \"2438mm\".",
        "type": ["number", "string"],
    ]
    static let measured: JSONValue = [
        "description": "A dimension. A bare length is an unverified manual entry. Object form records provenance.",
        "anyOf": [
            length,
            ["type": "object", "required": ["value"], "properties": [
                "value": length,
                "source": ["type": "string", "enum": .array(MeasurementSource.allCases.map { .string($0.rawValue) })],
                "uncertainty": length,
                "status": ["type": "string", "enum": ["unverified", "verified"]],
                "note": ["type": "string"],
            ]],
        ],
    ]
    static let profile: JSONValue = [
        "description": .string("Trim profile: a preset id (\(TrimProfile.presets.map(\.id).joined(separator: ", "))) or {faceWidth, thickness, id, name}."),
        "anyOf": [["type": "string"], ["type": "object", "required": ["faceWidth"]]],
    ]
    static let wall: JSONValue = [
        "type": "object", "required": ["width", "height"],
        "description": "One flat wall. Origin bottom-left at the floor, x right, y up, facing the wall.",
        "properties": [
            "id": ["type": "string"], "name": ["type": "string"],
            "width": measured, "height": measured,
            "openings": ["type": "array", "items": ["type": "object", "required": ["id", "kind", "x", "width", "height"], "properties": [
                "id": ["type": "string"], "kind": ["type": "string", "enum": ["door", "window", "opening"]],
                "x": measured, "y": measured, "width": measured, "height": measured, "casingWidth": length,
            ]]],
            "obstructions": ["type": "array", "items": ["type": "object", "required": ["id", "centerX", "centerY"], "properties": [
                "id": ["type": "string"], "kind": ["type": "string", "enum": ["outlet", "lightSwitch", "vent", "thermostat", "other"]],
                "centerX": length, "centerY": length, "width": length, "height": length,
                "detectedBy": ["type": "string", "enum": ["vision", "manual", "scan"]], "confidence": ["type": "number"],
                "confirmed": ["type": "boolean"],
            ]]],
        ],
    ]
    static let extent: JSONValue = [
        "type": "object",
        "description": "Part of the wall to treat. bottom/top from the floor (top omitted = full height minus ceilingGap); left/right insets.",
        "properties": ["bottom": length, "top": length, "ceilingGap": length, "left": length, "right": length],
    ]
    static let common: JSONValue = [
        "type": "object",
        "properties": ["openingClearance": length, "minPieceLength": length, "minReveal": length, "cutTolerance": length],
    ]
    static let style: JSONValue = [
        "type": "object", "required": ["type"],
        "properties": [
            "type": ["type": "string", "enum": ["boardAndBatten", "pictureFrame"]],
            "options": [
                "type": "object",
                "description": "boardAndBatten: columns | targetSpacing, rows, battenProfile, railProfile, topRail, bottomRail, edgeBattens, common. pictureFrame: profile, rows, targetFrameWidth, margin, minFrameSize, common.",
                "properties": [
                    "columns": ["type": "integer", "minimum": 1], "targetSpacing": length, "rows": ["type": "integer", "minimum": 1],
                    "battenProfile": profile, "railProfile": profile, "topRail": ["type": "boolean"], "bottomRail": ["type": "boolean"],
                    "edgeBattens": ["type": "boolean"], "profile": profile, "targetFrameWidth": length, "margin": length,
                    "minFrameSize": length, "common": common,
                ],
            ],
        ],
    ]
    static func design(_ extra: [String: JSONValue] = [:]) -> JSONValue {
        var props: [String: JSONValue] = ["wall": wall, "extent": extent, "style": style]
        props.merge(extra) { $1 }
        return ["type": "object", "required": ["wall", "style"], "properties": .object(props)]
    }

    public static let tools: [ToolDescriptor] = [
        ToolDescriptor(name: "wall_layout",
            description: "Lay out board and batten or picture-frame molding on one wall, working around doors, windows and outlets. Returns every piece's position, open fields, warnings (covered outlets, thin reveals) and whether the measurements are good enough to cut from.",
            inputSchema: design()),
        ToolDescriptor(name: "wall_layout_alternatives",
            description: "Try nearby column/row counts or frame sizes and return the best few, ranked by fewest conflicts and closeness to the request. Use it to offer the customer options or to fix a layout that covers an outlet.",
            inputSchema: design(["limit": ["type": "integer", "minimum": 1, "maximum": 10]])),
        ToolDescriptor(name: "cut_list",
            description: "Cut list, stock board plan and materials total for a wall design. Prices appear only when supplied in cutList.stock; never invent them. Unverified measurements produce a DO NOT CUT banner.",
            inputSchema: design(["cutList": ["type": "object", "properties": [
                "kerf": length, "fraction": ["type": "integer"], "miterAllowance": length, "spareFactor": ["type": "number"],
                "stock": ["type": "array", "items": ["type": "object", "required": ["profileId", "length"], "properties": [
                    "profileId": ["type": "string"], "length": length, "unitPrice": ["type": "number"], "sku": ["type": "string"]]]],
            ]]])),
        ToolDescriptor(name: "render_elevation",
            description: "Render a dimensioned front elevation of a wall design as SVG.",
            inputSchema: design(["render": ["type": "object", "properties": [
                "wallColor": ["type": "string"], "trimColor": ["type": "string"], "showDimensions": ["type": "boolean"],
                "showPieceLabels": ["type": "boolean"], "pixelWidth": ["type": "number"]]]])),
        ToolDescriptor(name: "verify_measurement",
            description: "Record a checked dimension on a wall (tape or laser), marking it verified. field is width, height, or openings.<id>.<x|y|width|height>. Returns the updated wall.",
            inputSchema: ["type": "object", "required": ["wall", "field", "value", "source"], "properties": [
                "wall": wall, "field": ["type": "string"], "value": length,
                "source": ["type": "string", "enum": ["tape", "laser", "arTap", "manual"]]]]),
    ]

    // MARK: Inputs

    struct CutListInput: Decodable { var cutList: CutListOptions? }
    struct AlternativesInput: Decodable { var limit: Int? }
    struct RenderInput: Decodable { var render: ElevationSVG.Style? }
    struct VerifyInput: Decodable { var wall: WallSpec; var field: String; var value: Length; var source: MeasurementSource }

    public struct AlternativeSummary: Codable, Sendable {
        public var label: String
        public var score: Double
        public var style: PanelStyle
        public var summary: LayoutSummary
        public var issues: [LayoutIssue]
    }

    public struct RenderOutput: Codable, Sendable { public var svg: String }

    // MARK: Dispatch

    public static func call(_ name: String, input: Data) throws -> Data {
        let dec = JSONDecoder()
        func decode<T: Decodable>(_ t: T.Type) throws -> T {
            do { return try dec.decode(t, from: input) } catch { throw ToolError.badInput(describe(error)) }
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        do {
            switch name {
            case "wall_layout":
                return try enc.encode(WallPanelEngine.layout(decode(WallDesignRequest.self)))
            case "wall_layout_alternatives":
                let req = try decode(WallDesignRequest.self)
                let limit = try decode(AlternativesInput.self).limit ?? 4
                let alts = WallPanelEngine.alternatives(req, limit: limit).map {
                    AlternativeSummary(label: $0.label, score: $0.score, style: $0.style, summary: $0.layout.summary, issues: $0.layout.issues)
                }
                return try enc.encode(alts)
            case "cut_list":
                let req = try decode(WallDesignRequest.self)
                let opts = try decode(CutListInput.self).cutList ?? CutListOptions()
                return try enc.encode(CutListBuilder.build(WallPanelEngine.layout(req), options: opts))
            case "render_elevation":
                let req = try decode(WallDesignRequest.self)
                let style = try decode(RenderInput.self).render ?? ElevationSVG.Style()
                return try enc.encode(RenderOutput(svg: ElevationSVG.render(WallPanelEngine.layout(req), style: style)))
            case "verify_measurement":
                let v = try decode(VerifyInput.self)
                return try enc.encode(verify(v.wall, field: v.field, value: v.value, source: v.source))
            default:
                throw ToolError.unknownTool(name)
            }
        } catch let e as LayoutError {
            throw ToolError.failed(e.description)
        }
    }

    public static func verify(_ wall: WallSpec, field: String, value: Length, source: MeasurementSource) throws -> WallSpec {
        var w = wall
        let parts = field.split(separator: ".").map(String.init)
        switch parts.count {
        case 1 where parts[0] == "width": w.width = w.width.verifying(with: value, source: source)
        case 1 where parts[0] == "height": w.height = w.height.verifying(with: value, source: source)
        case 3 where parts[0] == "openings":
            guard let i = w.openings.firstIndex(where: { $0.id == parts[1] }) else { throw ToolError.badInput("No opening \(parts[1]).") }
            switch parts[2] {
            case "x": w.openings[i].x = w.openings[i].x.verifying(with: value, source: source)
            case "y": w.openings[i].y = w.openings[i].y.verifying(with: value, source: source)
            case "width": w.openings[i].width = w.openings[i].width.verifying(with: value, source: source)
            case "height": w.openings[i].height = w.openings[i].height.verifying(with: value, source: source)
            default: throw ToolError.badInput("Unknown opening field \(parts[2]).")
            }
        default: throw ToolError.badInput("Unknown field \(field).")
        }
        return w
    }

    static func describe(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return "\(error)" }
        func path(_ c: DecodingError.Context) -> String { c.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".") }
        switch e {
        case .keyNotFound(let k, let c): return "Missing \(path(c).isEmpty ? "" : path(c) + ".")\(k.stringValue)."
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c): return "\(path(c)): \(c.debugDescription)"
        @unknown default: return "\(error)"
        }
    }
}
