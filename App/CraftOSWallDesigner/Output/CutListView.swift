import SwiftUI
import CraftCore
import WallPanelEngine
import CutList

struct CutListView: View {
    @Environment(DesignSession.self) private var session

    var body: some View {
        if let r = session.cutList {
            ScrollView {
                VStack(spacing: 22) {
                    summary(r)
                    if let banner = r.banner {
                        Label(banner, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline).foregroundStyle(Theme.warning)
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.warning.opacity(0.1), in: .rect(cornerRadius: Theme.radius))
                    }
                    Card(title: "Cuts", spacing: 12) {
                        ForEach(Array(r.items.enumerated()), id: \.element.label) { n, item in
                            if n > 0 { Divider() }
                            CutRow(item: item)
                        }
                    }
                    Card(title: "Shopping list", spacing: 12) {
                        ForEach(Array(r.materials.enumerated()), id: \.offset) { n, m in
                            if n > 0 { Divider() }
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(m.quantity) ×").font(.headline.monospacedDigit()).foregroundStyle(Theme.wood)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(m.profileName), \(m.stockLength.formattedFeetInches())")
                                    if m.spares > 0 { Text("Includes \(m.spares) spare").font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                if let e = m.extendedPrice { Text(e, format: .currency(code: "USD")).monospacedDigit() }
                            }
                        }
                    }
                    Card(title: "How to cut each board", spacing: 12) {
                        ForEach(Array(r.boards.enumerated()), id: \.offset) { n, b in
                            if n > 0 { Divider() }
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("Board \(n + 1)").fontWeight(.semibold)
                                    Spacer()
                                    Text("\(profileName(b.profileId)), \(b.stockLength.formattedFeetInches())").foregroundStyle(.secondary)
                                }
                                .font(.subheadline)
                                Text(b.cuts.joined(separator: "  ")).font(.body.monospaced().weight(.medium))
                                Text("\(b.offcut.formattedInches()) left over").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(Theme.padding)
            }
            .screenBackground()
            .navigationTitle("Cut list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ShareLink(item: CutListText.render(r, title: "Cut list – \(session.wall.name ?? session.wall.id)"))
            }
        } else {
            ContentUnavailableView("No layout", systemImage: "exclamationmark.triangle", description: Text("Fix the design first."))
        }
    }

    private func summary(_ r: CutListResult) -> some View {
        HStack(alignment: .top) {
            Stat(value: "\(r.materials.reduce(0) { $0 + $1.quantity })", label: "boards to buy")
            Stat(value: "\(r.items.reduce(0) { $0 + $1.quantity })", label: "cuts")
            if let cost = r.totals.materialCost {
                Stat(value: cost.formatted(.currency(code: "USD").precision(.fractionLength(0))), label: "materials")
            }
            Stat(value: String(format: "%.0f%%", r.totals.wastePercent), label: "waste")
        }
        .padding(.vertical, 18).padding(.horizontal, 8)
        .foregroundStyle(Theme.cream)
        .background(Theme.wall, in: .rect(cornerRadius: Theme.radius))
    }
}

private struct Stat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
            Text(label).font(.caption).opacity(0.85)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The name carpenters know, instead of the internal id.
private func profileName(_ id: String) -> String {
    id.first?.isNumber == true ? id : TrimProfile.presets.first { $0.id == id }?.name ?? id
}

private struct CutRow: View {
    let item: CutItem

    var body: some View {
        HStack(spacing: 14) {
            Text(item.label)
                .font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(Theme.onBrand)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width: 44, height: 44)
                .background(Theme.brand, in: .rect(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text("\(item.quantity) × \(item.lengthText)").font(.title3.weight(.semibold).monospacedDigit())
                HStack(spacing: 7) {
                    BoardEnds(start: item.startCut == .miter45, end: item.endCut == .miter45)
                        .fill(Theme.wood).frame(width: 34, height: 10).accessibilityHidden(true)
                    Text("\(profileName(item.profileId)), \(ends)").font(.subheadline).foregroundStyle(.secondary)
                }
                if let n = item.note { Text(n).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
    }

    private var ends: String {
        switch (item.startCut, item.endCut) {
        case (.square, .square): return "square ends"
        case (.miter45, .miter45): return "45° both ends"
        default: return "45° one end"
        }
    }
}

/// A board seen from the front, with square or mitered ends.
private struct BoardEnds: Shape {
    let start: Bool
    let end: Bool
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + (start ? r.height : 0), y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - (end ? r.height : 0), y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
        }
    }
}
