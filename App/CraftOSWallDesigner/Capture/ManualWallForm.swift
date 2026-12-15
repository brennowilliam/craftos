import SwiftUI
import CraftCore

/// For devices without LiDAR, the Simulator, or when the tape is already out.
struct ManualWallForm: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session
    @State private var width = "10' 0\""
    @State private var height = "8' 0\""
    @State private var source: MeasurementSource = .tape
    @State private var error: String?

    var body: some View {
        Form {
            Section("Wall") {
                LengthField(title: "Width", text: $width)
                LengthField(title: "Height", text: $height)
                Picker("Measured with", selection: $source) {
                    Text("Tape").tag(MeasurementSource.tape)
                    Text("Laser").tag(MeasurementSource.laser)
                    Text("Rough guess").tag(MeasurementSource.manual)
                }
            }
            Section {
                Text("You can add outlets later in the AR preview. Tape and laser values count as verified.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .themedList()
        .safeAreaInset(edge: .bottom) {
            Button("Design this wall", action: design).buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, Theme.padding).padding(.vertical, 10)
        }
        .hidesTabBar()
        .navigationTitle("Enter wall size")
    }

    private func design() {
        do {
            let status: VerificationStatus = source == .manual ? .unverified : .verified
            let wall = WallSpec(id: "manual-\(UUID().uuidString.prefix(6))", name: "Wall",
                                width: Measured(try Length(parsing: width), source: source, status: status),
                                height: Measured(try Length(parsing: height), source: source, status: status))
            session.resetDesign()
            session.walls = [wall]
            session.select(wall)
            path.append(.design)
        } catch {
            self.error = "\(error)"
        }
    }
}

/// Text field that accepts carpenter notation: 8' 2 1/2", 98.5in, 2500mm.
struct LengthField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("e.g. 8' 2 1/2\"", text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .foregroundStyle((try? Length(parsing: text)) == nil ? .red : .primary)
        }
    }
}
