import SwiftUI
import CraftCore
import WallPanelEngine

struct DesignerView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session

    var body: some View {
        @Bindable var s = session
        List {
            Section {
                switch session.layoutResult {
                case .success(let layout):
                    ElevationView(layout: layout)
                        .listRowInsets(EdgeInsets())
                    ReadinessBadge(readiness: layout.readiness)
                    Text(summaryLine(layout)).font(.footnote).foregroundStyle(.secondary)
                case .failure(let error):
                    Label(String(describing: error), systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }

            Section("Style") {
                Picker("Style", selection: $s.styleKind) {
                    ForEach(StyleKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch session.styleKind {
                case .boardAndBatten:
                    Stepper("Columns: \(session.boardAndBatten.columns ?? 1)",
                            value: Binding(get: { session.boardAndBatten.columns ?? 6 },
                                           set: { session.boardAndBatten.columns = $0; session.boardAndBatten.targetSpacing = nil }),
                            in: 1...30)
                    Stepper("Rows: \(session.boardAndBatten.rows)", value: $s.boardAndBatten.rows, in: 1...8)
                    ProfilePicker(title: "Battens", profile: $s.boardAndBatten.battenProfile)
                    Toggle("Baseboard is the bottom rail", isOn: Binding(
                        get: { !session.boardAndBatten.bottomRail }, set: { session.boardAndBatten.bottomRail = !$0 }))
                case .pictureFrame:
                    Stepper("Rows: \(session.pictureFrame.rows)", value: $s.pictureFrame.rows, in: 1...4)
                    InchSlider(title: "Frame width", value: $s.pictureFrame.targetFrameWidth, range: 12...60)
                    InchSlider(title: "Margin", value: $s.pictureFrame.margin, range: 1...8)
                    ProfilePicker(title: "Molding", profile: $s.pictureFrame.profile)
                }
            }

            Section("Height") {
                Toggle("Full height", isOn: Binding(
                    get: { session.extent.top == nil },
                    set: { session.extent.top = $0 ? nil : .inches(36) }))
                if session.extent.top != nil {
                    InchSlider(title: "Top at", value: Binding(get: { session.extent.top ?? .inches(36) }, set: { session.extent.top = $0 }),
                               range: 24...72)
                }
                InchSlider(title: "Baseboard", value: $s.extent.bottom, range: 0...10)
            }

            if let layout = session.layout, !layout.issues.isEmpty {
                Section("Check") {
                    ForEach(Array(layout.issues.enumerated()), id: \.offset) { _, issue in
                        Label(issue.message, systemImage: issue.severity == .info ? "info.circle" : "exclamationmark.triangle")
                            .foregroundStyle(issue.severity == .info ? Color.secondary : Color.orange)
                            .font(.footnote)
                    }
                }
                if layout.issues.contains(where: { $0.severity >= .warning }) {
                    Section("Try instead") {
                        ForEach(Array(session.alternatives.enumerated()), id: \.offset) { _, alt in
                            Button {
                                session.apply(alt)
                            } label: {
                                HStack {
                                    Text(alt.label)
                                    Spacer()
                                    let warnings = alt.layout.issues.filter { $0.severity >= .warning }.count
                                    Text(warnings == 0 ? "no conflicts" : "\(warnings) warnings")
                                        .font(.caption).foregroundStyle(warnings == 0 ? .green : .orange)
                                }
                            }
                        }
                    }
                }
            }

            Section("Outlets and switches") {
                ForEach(session.wall.obstructions, id: \.id) { o in
                    HStack {
                        Text("\(o.kind == .lightSwitch ? "Switch" : "Outlet") \(o.id)")
                        Text("\(o.centerX.formattedInches(denominator: 4)) → \(o.centerY.formattedInches(denominator: 4)) ↑")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if !o.confirmed {
                            Button("Keep") { session.confirmObstruction(o.id, keep: true) }.buttonStyle(.borderless)
                        }
                        Button(role: .destructive) { session.confirmObstruction(o.id, keep: false) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                Text("Add them in the AR preview: tap an outlet, or let detection find them.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button { path.append(.ar) } label: { Label("See it on the wall (AR)", systemImage: "arkit") }
                Button { path.append(.verify) } label: { Label("Verify measurements", systemImage: "checkmark.seal") }
                Button { path.append(.cutList) } label: { Label("Cut list and materials", systemImage: "list.bullet.rectangle") }
            }
        }
        .navigationTitle(session.wall.name ?? "Design")
        .navigationBarTitleDisplayMode(.inline)
    }

    func summaryLine(_ l: WallLayout) -> String {
        var parts: [String] = []
        if let c = l.summary.columns, let r = l.summary.rows { parts.append("\(c) × \(r)") }
        if let w = l.summary.clearColumnWidth { parts.append("\(w.formattedInches(denominator: 16)) \(l.style == "pictureFrame" ? "frames" : "spacing")") }
        if let n = l.summary.frameCount { parts.append("\(n) frames") }
        parts.append("\(l.summary.totalTrimLength.formattedFeetInches(denominator: 2)) of trim")
        return parts.joined(separator: " · ")
    }
}

struct ReadinessBadge: View {
    let readiness: Readiness
    var body: some View {
        if readiness.level == .cutReady {
            Label("Cut-ready: all key dimensions verified", systemImage: "checkmark.seal.fill").foregroundStyle(.green).font(.footnote)
        } else {
            Label("Concept: verify \(readiness.needsVerification.count) dimension(s) before cutting", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange).font(.footnote)
        }
    }
}

struct ProfilePicker: View {
    let title: String
    @Binding var profile: TrimProfile
    var body: some View {
        Picker(title, selection: $profile) {
            ForEach(TrimProfile.presets, id: \.self) { Text($0.name).tag($0) }
        }
    }
}

/// Slider in 1/4" steps showing carpenter notation.
struct InchSlider: View {
    let title: String
    @Binding var value: Length
    let range: ClosedRange<Double>
    var body: some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text(value.formattedInches(denominator: 4)).monospacedDigit() }
            Slider(value: Binding(get: { value.inches }, set: { value = .inches(($0 * 4).rounded() / 4) }), in: range)
        }
    }
}
