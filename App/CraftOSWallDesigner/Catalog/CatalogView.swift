import SwiftUI
import CraftCore

/// The boards a carpenter buys and what they pay, which turns cut lists into costs.
struct CatalogView: View {
    @Environment(JobStore.self) private var store

    var body: some View {
        List {
            Section {
                ForEach(TrimProfile.presets, id: \.id) { profile in
                    NavigationLink { ProfilePrices(profile: profile) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name)
                                Text("\(profile.faceWidth.formattedInches(denominator: 8)) face · \(profile.thickness.formattedInches(denominator: 8)) thick")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            let priced = AppSettings.stockLengths.filter { store.settings.price(profile.id, $0) != nil }.count
                            Text(priced == 0 ? "No prices" : "\(priced) of \(AppSettings.stockLengths.count) priced")
                                .font(.footnote).foregroundStyle(priced == 0 ? .tertiary : .secondary)
                        }
                    }
                }
            } header: {
                Text("Trim and boards")
            } footer: {
                Text("Enter what you pay per board. Cut lists, PDFs and job totals use these prices.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Catalog")
    }
}

private struct ProfilePrices: View {
    let profile: TrimProfile
    @Environment(JobStore.self) private var store

    var body: some View {
        List {
            Section("Price per board") {
                ForEach(AppSettings.stockLengths, id: \.self) { feet in
                    HStack {
                        Text("\(feet)' board")
                        Spacer()
                        TextField("$0.00", value: Binding(
                            get: { store.settings.price(profile.id, feet) },
                            set: { store.settings.setPrice(profile.id, feet, $0) }), format: .currency(code: "USD"))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 120)
                    }
                }
            }
            Section("Profile") {
                LabeledContent("Face width", value: profile.faceWidth.formattedInches(denominator: 16))
                LabeledContent("Thickness", value: profile.thickness.formattedInches(denominator: 16))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(profile.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
