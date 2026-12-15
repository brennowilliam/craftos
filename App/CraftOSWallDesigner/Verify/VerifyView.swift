import SwiftUI
import CraftCore
import WallPanelEngine

/// Lists every dimension that decides a cut, with where it came from, and lets the carpenter
/// replace scanned values with tape or laser readings. Cut lists stay "concept" until this is done.
struct VerifyView: View {
    @Environment(DesignSession.self) private var session
    @State private var editing: Field?

    struct Field: Identifiable, Hashable {
        let id: String       // "width", "height", "openings.W1.x" …
        let name: String
        let measured: Measured
    }

    var fields: [Field] {
        let w = session.wall
        var out = [Field(id: "width", name: "Wall width", measured: w.width),
                   Field(id: "height", name: "Wall height", measured: w.height)]
        for o in w.openings {
            let label = o.name ?? "\(o.kind.rawValue.capitalized) \(o.id)"
            out += [Field(id: "openings.\(o.id).x", name: "\(label): left edge from corner", measured: o.x),
                    Field(id: "openings.\(o.id).y", name: "\(label): bottom from floor", measured: o.y),
                    Field(id: "openings.\(o.id).width", name: "\(label): width", measured: o.width),
                    Field(id: "openings.\(o.id).height", name: "\(label): height", measured: o.height)]
        }
        return out
    }

    private func isVerified(_ f: Field) -> Bool { f.measured.isCutGrade(tolerance: .inches(1.0 / 8)) }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                let done = fields.filter(isVerified).count
                VStack(alignment: .leading, spacing: 10) {
                    Text(done == fields.count ? "Ready to cut" : "\(done) of \(fields.count) checked")
                        .font(.system(.title2, design: .rounded, weight: .bold)).contentTransition(.numericText())
                    ProgressView(value: Double(done), total: Double(fields.count)).tint(Theme.cream)
                    Text("Measure widths at a few heights and use the smallest. Scans are within an inch or so; cuts need 1/16\".")
                        .font(.footnote).opacity(0.85)
                }
                .foregroundStyle(Theme.cream)
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.wall, in: .rect(cornerRadius: Theme.radius))
                .animation(.snappy, value: done)

                Card(title: "Measure these before cutting", spacing: 12) {
                    ForEach(Array(fields.enumerated()), id: \.element.id) { n, f in
                        if n > 0 { Divider() }
                        Button { editing = f } label: { row(f) }.buttonStyle(.plain)
                    }
                }
                .sensoryFeedback(.success, trigger: done)
            }
            .padding(Theme.padding)
        }
        .screenBackground()
        .navigationTitle("Verify")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { f in
            MeasurementEntry(field: f) { value, source in
                apply(f.id, value: value, source: source)
                editing = nil
            }
            .presentationDetents([.medium])
        }
    }

    private func row(_ f: Field) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon(f.measured.source)).foregroundStyle(Theme.wood).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name).multilineTextAlignment(.leading)
                Text(provenance(f.measured)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(f.measured.value.formattedFeetInches()).font(.body.weight(.semibold).monospacedDigit())
            Image(systemName: isVerified(f) ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3).foregroundStyle(isVerified(f) ? Theme.good : Theme.warning)
                .accessibilityLabel(isVerified(f) ? "Checked" : "Not checked")
        }
        .contentShape(.rect)
    }

    private func icon(_ source: MeasurementSource) -> String {
        switch source {
        case .lidarScan: return "cube.transparent"
        case .arTap: return "viewfinder"
        case .laser: return "laser.burst"
        case .tape: return "ruler"
        case .manual: return "pencil"
        case .derived: return "function"
        case .assumed: return "questionmark.circle"
        }
    }

    private func provenance(_ m: Measured) -> String {
        let name: String
        switch m.source {
        case .lidarScan: name = "From the scan"
        case .arTap: name = "Measured in AR"
        case .laser: name = "Laser"
        case .tape: name = "Tape"
        case .manual: name = "Entered by hand"
        case .derived: name = "Calculated"
        case .assumed: name = "Assumed"
        }
        return m.uncertainty.map { "\(name), ±\($0.formattedInches(denominator: 16))" } ?? name
    }

    func apply(_ id: String, value: Length, source: MeasurementSource) {
        var w = session.wall
        let parts = id.split(separator: ".").map(String.init)
        switch parts.count {
        case 1 where parts[0] == "width": w.width = w.width.verifying(with: value, source: source)
        case 1 where parts[0] == "height": w.height = w.height.verifying(with: value, source: source)
        case 3:
            guard let i = w.openings.firstIndex(where: { $0.id == parts[1] }) else { return }
            switch parts[2] {
            case "x": w.openings[i].x = w.openings[i].x.verifying(with: value, source: source)
            case "y": w.openings[i].y = w.openings[i].y.verifying(with: value, source: source)
            case "width": w.openings[i].width = w.openings[i].width.verifying(with: value, source: source)
            case "height": w.openings[i].height = w.openings[i].height.verifying(with: value, source: source)
            default: return
            }
        default: return
        }
        session.wall = w
    }
}

struct MeasurementEntry: View {
    let field: VerifyView.Field
    let onSave: (Length, MeasurementSource) -> Void
    @State private var text = ""
    @State private var source: MeasurementSource = .tape

    var body: some View {
        NavigationStack {
            Form {
                Section(field.name) {
                    LengthField(title: "Measured", text: $text)
                    Picker("With", selection: $source) {
                        Text("Tape").tag(MeasurementSource.tape)
                        Text("Laser").tag(MeasurementSource.laser)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Text("Current value: \(field.measured.value.formattedFeetInches())").foregroundStyle(.secondary)
                }
            }
            .themedList()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if let v = try? Length(parsing: text) { onSave(v, source) } }
                        .disabled((try? Length(parsing: text)) == nil)
                }
            }
            .onAppear { text = field.measured.value.formattedFeetInches() }
        }
    }
}
