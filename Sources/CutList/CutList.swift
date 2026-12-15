import Foundation
import CraftCore
import WallPanelEngine

/// A stock length you can buy for a profile, with an optional price you supply.
/// Prices are never invented: with no price, totals show quantities only.
public struct StockOption: Hashable, Codable, Sendable {
    public var profileId: String
    public var length: Length
    public var unitPrice: Double?
    public var sku: String?

    public init(profileId: String, length: Length, unitPrice: Double? = nil, sku: String? = nil) {
        self.profileId = profileId; self.length = length; self.unitPrice = unitPrice; self.sku = sku
    }
}

public struct CutListOptions: Hashable, Codable, Sendable {
    /// Saw blade kerf.
    public var kerf: Length
    /// Cut lengths are rounded to the nearest 1/`fraction` inch.
    public var fraction: Int
    /// Extra length consumed by each mitered piece (the miter's waste triangle). Defaults to the face width.
    public var miterAllowance: Length?
    /// Spare stock to buy on top of the optimized count, as a fraction (0.10 = 10%).
    public var spareFactor: Double
    /// Stock lengths per profile. Profiles without entries default to 8', 12' and 16'.
    public var stock: [StockOption]

    public init(kerf: Length = .inches(1.0 / 8), fraction: Int = 16, miterAllowance: Length? = nil,
                spareFactor: Double = 0.10, stock: [StockOption] = []) {
        self.kerf = kerf; self.fraction = fraction; self.miterAllowance = miterAllowance
        self.spareFactor = spareFactor; self.stock = stock
    }

    enum CodingKeys: String, CodingKey { case kerf, fraction, miterAllowance, spareFactor, stock }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CutListOptions()
        kerf = try c.decodeIfPresent(Length.self, forKey: .kerf) ?? d.kerf
        fraction = try c.decodeIfPresent(Int.self, forKey: .fraction) ?? d.fraction
        miterAllowance = try c.decodeIfPresent(Length.self, forKey: .miterAllowance)
        spareFactor = try c.decodeIfPresent(Double.self, forKey: .spareFactor) ?? d.spareFactor
        stock = try c.decodeIfPresent([StockOption].self, forKey: .stock) ?? []
    }

    public static let defaultStockLengths: [Length] = [.feet(8), .feet(12), .feet(16)]

    func stockOptions(for profileId: String) -> [StockOption] {
        let own = stock.filter { $0.profileId == profileId && $0.length.millimeters > 0 }
        if !own.isEmpty { return own.sorted { $0.length < $1.length } }
        return CutListOptions.defaultStockLengths.map { StockOption(profileId: profileId, length: $0) }
    }
}

/// A line on the cut list: identical cuts grouped.
public struct CutItem: Hashable, Codable, Sendable {
    public var label: String
    public var profileId: String
    public var length: Length
    public var lengthText: String
    public var quantity: Int
    public var startCut: EndCut
    public var endCut: EndCut
    public var roles: [PieceRole]
    public var pieceIds: [String]
    public var note: String?
}

/// How one stock board gets cut.
public struct BoardPlan: Hashable, Codable, Sendable {
    public var profileId: String
    public var stockLength: Length
    /// Cut labels in cutting order.
    public var cuts: [String]
    public var used: Length
    public var offcut: Length
}

public struct MaterialLine: Hashable, Codable, Sendable {
    public var profileId: String
    public var profileName: String
    public var stockLength: Length
    public var sku: String?
    /// Boards the cutting plan uses.
    public var planned: Int
    public var spares: Int
    public var quantity: Int { planned + spares }
    public var unitPrice: Double?
    public var extendedPrice: Double? { unitPrice.map { $0 * Double(quantity) } }

    enum CodingKeys: String, CodingKey { case profileId, profileName, stockLength, sku, planned, spares, quantity, unitPrice, extendedPrice }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(profileId, forKey: .profileId)
        try c.encode(profileName, forKey: .profileName)
        try c.encode(stockLength, forKey: .stockLength)
        try c.encodeIfPresent(sku, forKey: .sku)
        try c.encode(planned, forKey: .planned)
        try c.encode(spares, forKey: .spares)
        try c.encode(quantity, forKey: .quantity)
        try c.encodeIfPresent(unitPrice, forKey: .unitPrice)
        try c.encodeIfPresent(extendedPrice, forKey: .extendedPrice)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileId = try c.decode(String.self, forKey: .profileId)
        profileName = try c.decode(String.self, forKey: .profileName)
        stockLength = try c.decode(Length.self, forKey: .stockLength)
        sku = try c.decodeIfPresent(String.self, forKey: .sku)
        planned = try c.decode(Int.self, forKey: .planned)
        spares = try c.decode(Int.self, forKey: .spares)
        unitPrice = try c.decodeIfPresent(Double.self, forKey: .unitPrice)
    }

    init(profileId: String, profileName: String, stockLength: Length, sku: String?, planned: Int, spares: Int, unitPrice: Double?) {
        self.profileId = profileId; self.profileName = profileName; self.stockLength = stockLength
        self.sku = sku; self.planned = planned; self.spares = spares; self.unitPrice = unitPrice
    }
}

public struct CutListTotals: Hashable, Codable, Sendable {
    /// Sum of installed piece lengths.
    public var installedLength: Length
    /// Sum of stock bought by the plan (spares excluded).
    public var plannedStockLength: Length
    /// Share of planned stock that ends up as offcuts and kerf.
    public var wastePercent: Double
    /// Only when every material line has a price.
    public var materialCost: Double?
}

public struct CutListResult: Hashable, Codable, Sendable {
    public var wallId: String
    public var readiness: Readiness
    /// Shown at the top of the cut list when measurements are not verified.
    public var banner: String?
    public var items: [CutItem]
    public var boards: [BoardPlan]
    public var materials: [MaterialLine]
    public var totals: CutListTotals
    public var notes: [String]
}

public enum CutListBuilder {

    public static func build(_ layout: WallLayout, options: CutListOptions = CutListOptions()) -> CutListResult {
        var notes: [String] = []

        // 1. Split pieces longer than the longest stock, with joints over battens where possible.
        struct Cut { var pieceId: String; var profileId: String; var role: PieceRole; var length: Length
                     var startCut: EndCut; var endCut: EndCut; var note: String? }
        var cuts: [Cut] = []
        for p in layout.pieces {
            let maxStock = options.stockOptions(for: p.profileId).map(\.length).max() ?? .feet(16)
            if p.length <= maxStock {
                cuts.append(Cut(pieceId: p.id, profileId: p.profileId, role: p.role,
                                length: p.length.roundedToInchFraction(options.fraction),
                                startCut: p.startCut, endCut: p.endCut, note: nil))
                continue
            }
            let joints = jointPositions(for: p, in: layout, maxStock: maxStock - options.kerf)
            var start = p.orientation == .horizontal ? p.rect.minX : p.rect.minY
            let stops = joints + [p.orientation == .horizontal ? p.rect.maxX : p.rect.maxY]
            for (i, stop) in stops.enumerated() {
                let last = i == stops.count - 1
                cuts.append(Cut(pieceId: "\(p.id).\(i + 1)", profileId: p.profileId, role: p.role,
                                length: (stop - start).roundedToInchFraction(options.fraction),
                                startCut: i == 0 ? p.startCut : .miter45, endCut: last ? p.endCut : .miter45,
                                note: last ? nil : "Scarf joint at \(stop.formattedInches()) from the left"))
                start = stop
            }
            notes.append("\(p.id) is longer than the longest \(p.profileId) stock (\(maxStock.formattedFeetInches())); it is split into \(stops.count) pieces joined with 45° scarf joints\(joints.isEmpty ? "" : " over battens").")
        }

        // 2. Group identical cuts and label them A, B, C… (longest first within each profile).
        struct Key: Hashable { var profileId: String; var mm: Int; var start: EndCut; var end: EndCut }
        var groups: [Key: [Cut]] = [:]
        for c in cuts {
            let k = Key(profileId: c.profileId, mm: Int((c.length.millimeters * 100).rounded()), start: c.startCut, end: c.endCut)
            groups[k, default: []].append(c)
        }
        let sortedKeys = groups.keys.sorted {
            if $0.profileId != $1.profileId { return $0.profileId < $1.profileId }
            if $0.mm != $1.mm { return $0.mm > $1.mm }
            return ($0.start.rawValue, $0.end.rawValue) < ($1.start.rawValue, $1.end.rawValue)
        }
        var items: [CutItem] = []
        for (i, k) in sortedKeys.enumerated() {
            let g = groups[k]!
            let len = g[0].length
            items.append(CutItem(label: label(i), profileId: k.profileId, length: len, lengthText: len.formattedInches(denominator: options.fraction),
                                 quantity: g.count, startCut: k.start, endCut: k.end,
                                 roles: Array(Set(g.map(\.role))).sorted { $0.rawValue < $1.rawValue },
                                 pieceIds: g.map(\.pieceId).sorted(), note: g.compactMap(\.note).first))
        }

        // 3. Pack cuts onto stock, per profile.
        var boards: [BoardPlan] = []
        var materials: [MaterialLine] = []
        var plannedStock = Length.zero
        var allPriced = true
        var cost = 0.0
        let profileIds = Array(Set(items.map(\.profileId))).sorted()
        for pid in profileIds {
            let profile = layout.profile(pid)
            let allowance = options.miterAllowance ?? profile?.faceWidth ?? .zero
            var pieces: [(label: String, consume: Length)] = []
            for item in items where item.profileId == pid {
                let mitered = item.startCut == .miter45 || item.endCut == .miter45
                for _ in 0..<item.quantity { pieces.append((item.label, item.length + (mitered ? allowance : .zero))) }
            }
            let stockOpts = options.stockOptions(for: pid)
            let packed = StockPacker.pack(pieces, stock: stockOpts, kerf: options.kerf)
            boards += packed.map { BoardPlan(profileId: pid, stockLength: $0.stock.length, cuts: $0.labels, used: $0.used, offcut: $0.stock.length - $0.used) }

            var byLength: [Length: (StockOption, Int)] = [:]
            for b in packed { byLength[b.stock.length, default: (b.stock, 0)].1 += 1 }
            let totalPlanned = packed.count
            var sparesLeft = Int((Double(totalPlanned) * options.spareFactor).rounded(.up))
            for len in byLength.keys.sorted(by: >) {
                let (opt, n) = byLength[len]!
                let spares = sparesLeft; sparesLeft = 0   // spares go on the longest stock
                let line = MaterialLine(profileId: pid, profileName: profile?.name ?? pid, stockLength: len, sku: opt.sku,
                                        planned: n, spares: spares, unitPrice: opt.unitPrice)
                plannedStock += len * Double(n)
                if let ext = line.extendedPrice { cost += ext } else { allPriced = false }
                materials.append(line)
            }
        }

        let installed = layout.pieces.reduce(Length.zero) { $0 + $1.length }
        let waste = plannedStock.millimeters > 0 ? max(0, 1 - installed.millimeters / plannedStock.millimeters) * 100 : 0
        let banner: String? = layout.readiness.level == .cutReady ? nil :
            "CONCEPT – DO NOT CUT. Verify \(layout.readiness.needsVerification.joined(separator: ", ")) with a tape or laser first. Quantities are fine for estimating."

        return CutListResult(
            wallId: layout.wallId, readiness: layout.readiness, banner: banner, items: items, boards: boards,
            materials: materials,
            totals: CutListTotals(installedLength: installed, plannedStockLength: plannedStock,
                                  wastePercent: (waste * 10).rounded() / 10,
                                  materialCost: allPriced && !materials.isEmpty ? (cost * 100).rounded() / 100 : nil),
            notes: notes)
    }

    static func label(_ i: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return i < 26 ? String(letters[i]) : String(letters[i / 26 - 1]) + String(letters[i % 26])
    }

    /// Joint positions along a long piece: greedily as far as the stock allows, preferring the
    /// centerline of a perpendicular piece it touches (so both ends nail into a batten).
    static func jointPositions(for p: TrimPiece, in layout: WallLayout, maxStock: Length) -> [Length] {
        let horizontal = p.orientation == .horizontal
        let start = horizontal ? p.rect.minX : p.rect.minY
        let end = horizontal ? p.rect.maxX : p.rect.maxY
        let preferred: [Length] = layout.pieces.compactMap { q in
            guard q.orientation != p.orientation else { return nil }
            let touches = horizontal ? q.rect.yRange.gap(to: p.rect.yRange) < .mm(1) : q.rect.xRange.gap(to: p.rect.xRange) < .mm(1)
            guard touches else { return nil }
            let c = horizontal ? q.rect.midX : q.rect.midY
            return c > start && c < end ? c : nil
        }.sorted()

        let minPiece = Length.inches(12)
        var joints: [Length] = []
        var s = start
        while end - s > maxStock {
            let limit = s + maxStock
            if let best = preferred.last(where: { $0 <= limit && $0 - s >= minPiece && end - $0 >= minPiece }) {
                joints.append(best)
                s = best
            } else {
                // No batten in reach: split the remainder evenly.
                let remaining = end - s
                let n = Int((remaining / maxStock).rounded(.up))
                let step = remaining / Double(n)
                for k in 1..<n { joints.append(s + step * Double(k)) }
                break
            }
        }
        return joints
    }
}
