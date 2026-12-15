import SwiftUI

struct SettingsView: View {
    @Binding var path: [Route]
    @Binding var tab: AppTab
    @Environment(JobStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                TextField("Company name", text: $store.settings.companyName)
                TextField("Phone", text: $store.settings.companyPhone).keyboardType(.phonePad)
            } header: {
                Text("Your business")
            } footer: {
                Text("Shown at the top of every PDF shop sheet.")
            }
            Section("Cutting") {
                Picker("Saw blade width", selection: $store.settings.kerfSixteenths) {
                    Text("1/16\"").tag(1)
                    Text("1/8\"").tag(2); Text("3/16\"").tag(3)
                }
                Stepper(value: $store.settings.sparePercent, in: 0...30, step: 5) {
                    LabeledContent("Spare boards", value: "\(store.settings.sparePercent)%")
                }
                LabeledContent("Units", value: "Feet and inches")
            }
            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
        }
        .navigationTitle("Settings")
    }
}
