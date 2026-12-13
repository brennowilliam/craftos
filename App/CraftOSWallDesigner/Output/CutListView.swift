import SwiftUI
import CraftCore
import WallPanelEngine
import CutList

struct CutListView: View {
    @Environment(DesignSession.self) private var session

    var body: some View {
        if let r = session.cutList {
            List {
                if let banner = r.banner {
                    Section {
                        Label(banner, systemImage: "exclamationmark.octagon.fill").foregroundStyle(.red).font(.footnote)
                    }
                }
                Section("Cuts") {
                    ForEach(r.items, id: \.label) { i in
                        HStack(alignment: .firstTextBaseline) {
                            Text(i.label).font(.headline.monospaced()).frame(width: 28)
                            VStack(alignment: .leading) {
                                Text("\(i.quantity) × \(i.lengthText)").font(.body.monospacedDigit())
                                Text("\(i.profileId) · \(ends(i))").font(.caption).foregroundStyle(.secondary)
                                if let n = i.note { Text(n).font(.caption2).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                Section("Boards") {
                    ForEach(Array(r.boards.enumerated()), id: \.offset) { n, b in
                        VStack(alignment: .leading) {
                            Text("#\(n + 1) \(b.profileId) \(b.stockLength.formattedFeetInches())")
                            Text("\(b.cuts.joined(separator: " ")) · offcut \(b.offcut.formattedInches())")
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Buy") {
                    ForEach(Array(r.materials.enumerated()), id: \.offset) { _, m in
                        HStack {
                            Text("\(m.quantity) × \(m.profileName), \(m.stockLength.formattedFeetInches())")
                            Spacer()
                            if let e = m.extendedPrice { Text(e, format: .currency(code: "USD")) }
                        }
                    }
                    Text("Waste \(r.totals.wastePercent, specifier: "%.1f")% · \(r.totals.installedLength.formattedFeetInches(denominator: 2)) installed")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Cut list")
            .toolbar {
                ShareLink(item: CutListText.render(r, title: "Cut list – \(session.wall.name ?? session.wall.id)"))
            }
        } else {
            ContentUnavailableView("No layout", systemImage: "exclamationmark.triangle", description: Text("Fix the design first."))
        }
    }

    func ends(_ i: CutItem) -> String {
        switch (i.startCut, i.endCut) {
        case (.square, .square): return "square ends"
        case (.miter45, .miter45): return "45° both ends"
        default: return "45° one end"
        }
    }
}
