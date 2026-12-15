import SwiftUI
import UniformTypeIdentifiers
import CraftCore
import WallPanelEngine
import CutList

/// Everything printed on the one-page shop sheet.
struct ShopSheet {
    var company, phone, job, customer, address, wall, style: String
    var layout: WallLayout
    var cutList: CutListResult
}

/// The shop sheet as a PDF, made when the user shares it.
struct ShopSheetPDF: Transferable {
    let sheet: ShopSheet

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { item in
            SentTransferredFile(try await MainActor.run { try item.write() })
        }
    }

    @MainActor func write() throws -> URL {
        let name = [sheet.job, sheet.wall].filter { !$0.isEmpty }.joined(separator: " - ").replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appending(path: "\(name.isEmpty ? "Shop sheet" : name).pdf")
        let renderer = ImageRenderer(content: ShopSheetPage(sheet: sheet))
        var box = CGRect(origin: .zero, size: ShopSheetPage.size)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        renderer.render { _, draw in
            pdf.beginPDFPage(nil)
            draw(pdf)
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return url
    }
}

/// US Letter page in the style of a shop drawing sheet.
struct ShopSheetPage: View {
    static let size = CGSize(width: 612, height: 792)
    let sheet: ShopSheet

    var body: some View {
        let r = sheet.cutList
        let verified = sheet.layout.readiness.level == .cutReady
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sheet.company.isEmpty ? "Shop sheet" : sheet.company).font(.system(size: 16, weight: .bold))
                    if !sheet.phone.isEmpty { Text(sheet.phone).font(.system(size: 9)) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(sheet.job).font(.system(size: 11, weight: .semibold))
                    Text([sheet.customer, sheet.address].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 9))
                    Text(Date.now.formatted(date: .long, time: .omitted)).font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            Rectangle().frame(height: 1.5)

            HStack(alignment: .firstTextBaseline) {
                Text("\(sheet.wall) · \(sheet.style) · \(sheet.layout.wall.width.formattedFeetInches(denominator: 8)) × \(sheet.layout.wall.height.formattedFeetInches(denominator: 8))")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(verified ? "VERIFIED" : "CONCEPT – DO NOT CUT")
                    .font(.system(size: 9, weight: .bold)).tracking(0.6)
                    .foregroundStyle(verified ? Color(red: 0.17, green: 0.48, blue: 0.29) : Color(red: 0.7, green: 0.2, blue: 0.1))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .overlay { Rectangle().strokeBorder(lineWidth: 1).foregroundStyle(verified ? Color(red: 0.17, green: 0.48, blue: 0.29) : Color(red: 0.7, green: 0.2, blue: 0.1)) }
            }
            ShopDrawing(layout: sheet.layout).frame(maxWidth: .infinity, maxHeight: 300)
                .overlay { Rectangle().strokeBorder(Color(white: 0.8), lineWidth: 0.5) }

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CUTS").font(.system(size: 9, weight: .bold)).tracking(0.6)
                    CutTable(items: Array(r.items.prefix(16)), size: 9)
                    if r.items.count > 16 { Text("+ \(r.items.count - 16) more in the app").font(.system(size: 8)).foregroundStyle(.secondary) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("MATERIALS").font(.system(size: 9, weight: .bold)).tracking(0.6)
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                        ForEach(Array(r.materials.enumerated()), id: \.offset) { _, m in
                            GridRow {
                                Text("\(m.quantity) ×").monospacedDigit()
                                Text("\(profileName(m.profileId).replacingOccurrences(of: " primed board", with: "")), \(m.stockLength.formattedFeetInches())")
                                Text(m.extendedPrice?.formatted(.currency(code: "USD")) ?? "").monospacedDigit().gridColumnAlignment(.trailing)
                            }
                        }
                        Divider().gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            Text("")
                            Text("Total").fontWeight(.semibold)
                            Text(r.totals.materialCost?.formatted(.currency(code: "USD")) ?? "—").fontWeight(.semibold).monospacedDigit()
                        }
                    }
                    .font(.system(size: 9))
                    Text("Waste \(String(format: "%.1f", r.totals.wastePercent))% · \(r.totals.installedLength.formattedFeetInches(denominator: 2)) installed")
                        .font(.system(size: 8)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let banner = r.banner { Text(banner).font(.system(size: 8)).foregroundStyle(.secondary) }
        }
        .padding(36)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Color(white: 0.1))
        .environment(\.colorScheme, .light)
    }
}
