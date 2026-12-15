import Foundation
import CraftCore
import WallPanelEngine

/// Plain-text cut list for sharing from the phone or printing for the saw.
public enum CutListText {
    public static func render(_ r: CutListResult, title: String? = nil) -> String {
        var out: [String] = []
        out.append(title ?? "Cut list – \(r.wallId)")
        if let b = r.banner { out.append(""); out.append("!! \(b)") }
        out.append("")
        out.append("CUTS")
        for i in r.items {
            let ends = i.startCut == .square && i.endCut == .square ? "square" :
                (i.startCut == .miter45 && i.endCut == .miter45 ? "45° both ends" : "45° one end")
            var line = "  \(i.label)  \(i.quantity) × \(i.lengthText)  \(i.profileId)  \(i.roles.map(\.rawValue).joined(separator: "/")), \(ends)"
            if let n = i.note { line += "  (\(n))" }
            out.append(line)
        }
        out.append("")
        out.append("BOARDS")
        for (n, b) in r.boards.enumerated() {
            out.append("  #\(n + 1) \(b.profileId) \(b.stockLength.formattedFeetInches()): \(b.cuts.joined(separator: " ")) – offcut \(b.offcut.formattedInches())")
        }
        out.append("")
        out.append("BUY")
        for m in r.materials {
            var line = "  \(m.quantity) × \(m.profileName), \(m.stockLength.formattedFeetInches())"
            if m.spares > 0 { line += " (incl. \(m.spares) spare)" }
            if let p = m.unitPrice, let e = m.extendedPrice { line += String(format: " @ $%.2f = $%.2f", p, e) }
            out.append(line)
        }
        out.append("")
        out.append("Installed trim \(r.totals.installedLength.formattedFeetInches(denominator: 2)), stock \(r.totals.plannedStockLength.formattedFeetInches()), waste \(String(format: "%.1f", r.totals.wastePercent))%")
        if let c = r.totals.materialCost { out.append(String(format: "Materials $%.2f before tax", c)) }
        for n in r.notes { out.append("Note: \(n)") }
        return out.joined(separator: "\n")
    }
}
