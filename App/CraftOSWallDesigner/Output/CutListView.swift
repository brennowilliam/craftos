import SwiftUI
import UniformTypeIdentifiers
import CraftCore
import WallPanelEngine
import CutList

struct CutListView: View {
    @Environment(DesignSession.self) private var session
    @Environment(JobStore.self) private var store

    var body: some View {
        if let r = session.cutList, let layout = session.layout {
            List {
                if let banner = r.banner {
                    Section {
                        Label(banner, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Theme.warning)
                    }
                }
                Section("Summary") {
                    LabeledContent("Boards to buy") { Text("\(r.materials.reduce(0) { $0 + $1.quantity })").monospacedDigit() }
                    LabeledContent("Cuts") { Text("\(r.items.reduce(0) { $0 + $1.quantity })").monospacedDigit() }
                    LabeledContent("Installed trim") { Text(r.totals.installedLength.formattedFeetInches(denominator: 2)).monospacedDigit() }
                    LabeledContent("Waste") { Text(String(format: "%.1f%%", r.totals.wastePercent)).monospacedDigit() }
                    LabeledContent("Materials") {
                        if let c = r.totals.materialCost { Text(c, format: .currency(code: "USD")).monospacedDigit().fontWeight(.semibold) }
                        else { Text("Add prices in Catalog").foregroundStyle(.tertiary) }
                    }
                }
                Section("Cuts") {
                    CutTable(items: r.items, size: 15)
                }
                Section("Materials") {
                    ForEach(Array(r.materials.enumerated()), id: \.offset) { _, m in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(m.quantity)").monospacedDigit().frame(width: 26, alignment: .leading).fontWeight(.semibold)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(m.profileName), \(m.stockLength.formattedFeetInches())")
                                Text(m.unitPrice.map { "\($0.formatted(.currency(code: "USD"))) each" + (m.spares > 0 ? " · \(m.spares) spare" : "") }
                                     ?? (m.spares > 0 ? "Includes \(m.spares) spare" : "No price"))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let e = m.extendedPrice { Text(e, format: .currency(code: "USD")).monospacedDigit() }
                        }
                    }
                }
                Section {
                    ForEach(Array(r.boards.enumerated()), id: \.offset) { n, b in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("Board \(n + 1)").fontWeight(.medium)
                                Spacer()
                                Text("\(profileName(b.profileId)), \(b.stockLength.formattedFeetInches())").font(.footnote).foregroundStyle(.secondary)
                            }
                            Text(b.cuts.joined(separator: " · ")).font(.callout.monospaced())
                            Text("\(b.offcut.formattedInches()) offcut").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Cutting plan")
                } footer: {
                    Text("Allows a \(store.settings.cutListOptions.kerf.formattedInches()) saw blade. Change it in Settings.")
                }
            }
            .listStyle(.insetGrouped)
            .hidesTabBar()
            .navigationTitle("Cut list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ShareLink(item: ShopSheetPDF(sheet: sheet(r, layout)), preview: SharePreview("Shop sheet.pdf")) {
                            Label("Export PDF shop sheet", systemImage: "doc.richtext")
                        }
                        ShareLink(item: CutListText.render(r, title: "Cut list – \(session.wall.name ?? session.wall.id)")) {
                            Label("Share as text", systemImage: "text.alignleft")
                        }
                    } label: { Label("Share", systemImage: "square.and.arrow.up") }
                }
            }
        } else {
            ContentUnavailableView("No layout", systemImage: "exclamationmark.triangle", description: Text("Fix the design first."))
        }
    }

    private func sheet(_ r: CutListResult, _ layout: WallLayout) -> ShopSheet {
        let job = store.job(session.jobID)
        return ShopSheet(company: store.settings.companyName, phone: store.settings.companyPhone,
                         job: job?.title ?? "", customer: job?.customer ?? "", address: job?.address ?? "",
                         wall: session.wall.name ?? "Wall", style: session.styleKind.rawValue, layout: layout, cutList: r)
    }
}

/// The name carpenters know, instead of the internal id.
func profileName(_ id: String) -> String {
    id.first?.isNumber == true ? id : TrimProfile.presets.first { $0.id == id }?.name ?? id
}

func endsText(_ i: CutItem) -> String {
    switch (i.startCut, i.endCut) {
    case (.square, .square): return "Square"
    case (.miter45, .miter45): return "45° / 45°"
    default: return "45° / Sq"
    }
}

/// Label, quantity, length, profile and ends as a table.
struct CutTable: View {
    let items: [CutItem]
    var size: CGFloat

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: size * 0.55) {
            GridRow {
                ForEach(["", "Qty", "Length", "Profile", "Ends"], id: \.self) {
                    Text($0.uppercased()).font(.system(size: size * 0.7, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(items, id: \.label) { i in
                GridRow(alignment: .firstTextBaseline) {
                    Text(i.label).font(.system(size: size, weight: .bold, design: .monospaced)).foregroundStyle(Theme.brand)
                    Text("\(i.quantity)").font(.system(size: size).monospacedDigit()).gridColumnAlignment(.trailing)
                    Text(i.lengthText).font(.system(size: size, weight: .semibold).monospacedDigit())
                    Text(profileName(i.profileId).replacingOccurrences(of: " primed board", with: "")).font(.system(size: size * 0.87))
                    Text(endsText(i)).font(.system(size: size * 0.87)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
