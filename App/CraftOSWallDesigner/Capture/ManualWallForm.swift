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
                Text("Add doors, windows and outlets from the designer. Tape and laser values count as verified.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            Button("Design this wall") {
                do {
                    let status: VerificationStatus = source == .manual ? .unverified : .verified
                    let wall = WallSpec(id: "manual", name: "Wall",
                                        width: Measured(try Length(parsing: width), source: source, status: status),
                                        height: Measured(try Length(parsing: height), source: source, status: status))
                    session.walls = [wall]
                    session.select(wall)
                    path.append(.design)
                } catch {
                    self.error = "\(error)"
                }
            }
        }
        .navigationTitle("Enter wall")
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
