import SwiftUI
import CraftCore
import WallPanelEngine

struct DesignerView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session
    @State private var showsDrawing = false

    var body: some View {
        @Bindable var s = session
        List {
            switch session.layoutResult {
            case .success(let layout):
                Section {
                    Button { showsDrawing = true } label: {
                        ShopDrawing(layout: layout)
                            .frame(maxWidth: .infinity, maxHeight: 340)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(6).background(.regularMaterial, in: .rect(cornerRadius: 6)).padding(6)
                            }
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    .accessibilityLabel("Drawing of the wall. Opens full screen.")
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(session.wall.sizeText).font(.headline.monospacedDigit())
                            Spacer()
                            ReadinessBadge(readiness: layout.readiness)
                        }
                        Text(summaryLine(layout)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                let problems = layout.issues.filter { $0.severity >= .warning }
                if !layout.issues.isEmpty {
                    Section {
                        NavigationLink { IssuesView() } label: {
                            Label(problems.isEmpty ? "\(layout.issues.count) note\(layout.issues.count == 1 ? "" : "s")"
                                                   : "\(problems.count) problem\(problems.count == 1 ? "" : "s") to fix",
                                  systemImage: problems.isEmpty ? "info.circle" : "exclamationmark.triangle.fill")
                                .foregroundStyle(problems.isEmpty ? Color.secondary : Theme.warning)
                        }
                    }
                }
            case .failure(let error):
                Section { Label(String(describing: error), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            }

            Section("Style") {
                Picker("Style", selection: $s.styleKind) {
                    ForEach(StyleKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }

            Section("Layout") {
                switch session.styleKind {
                case .boardAndBatten:
                    CountRow(title: "Columns", value: Binding(
                        get: { session.boardAndBatten.columns ?? 6 },
                        set: { session.boardAndBatten.columns = $0; session.boardAndBatten.targetSpacing = nil }), range: 1...30)
                    CountRow(title: "Rows", value: $s.boardAndBatten.rows, range: 1...8)
                    Toggle("Baseboard is the bottom rail", isOn: Binding(
                        get: { !session.boardAndBatten.bottomRail }, set: { session.boardAndBatten.bottomRail = !$0 }))
                case .pictureFrame:
                    CountRow(title: "Rows", value: $s.pictureFrame.rows, range: 1...4)
                    InchSlider(title: "Frame width", value: $s.pictureFrame.targetFrameWidth, range: 12...60)
                    InchSlider(title: "Margin", value: $s.pictureFrame.margin, range: 1...8)
                }
            }

            Section("Profiles") {
                switch session.styleKind {
                case .boardAndBatten:
                    ProfilePicker(title: "Battens", profile: $s.boardAndBatten.battenProfile)
                    ProfilePicker(title: "Rails", profile: Binding(
                        get: { session.boardAndBatten.railProfile ?? session.boardAndBatten.battenProfile },
                        set: { session.boardAndBatten.railProfile = $0 }))
                case .pictureFrame:
                    ProfilePicker(title: "Molding", profile: $s.pictureFrame.profile)
                }
            }

            Section("Extent") {
                Toggle("Full height", isOn: Binding(
                    get: { session.extent.top == nil },
                    set: { session.extent.top = $0 ? nil : .inches(36) }))
                if session.extent.top != nil {
                    InchSlider(title: "Top at", value: Binding(get: { session.extent.top ?? .inches(36) }, set: { session.extent.top = $0 }),
                               range: 24...72)
                }
                InchSlider(title: "Baseboard height", value: $s.extent.bottom, range: 0...10)
            }

            Section {
                ForEach(session.wall.obstructions, id: \.id) { o in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(o.kind == .lightSwitch ? "Switch" : "Outlet") \(o.id)")
                            Text("\(o.centerX.formattedInches(denominator: 4)) from left · \(o.centerY.formattedInches(denominator: 4)) up")
                                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !o.confirmed { Button("Keep") { session.confirmObstruction(o.id, keep: true) }.buttonStyle(.bordered).controlSize(.small) }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { session.confirmObstruction(o.id, keep: false) } }
                }
            } header: {
                Text("Outlets and switches")
            } footer: {
                Text("Add them in AR by turning on Outlets and tapping each one on the wall.")
            }
        }
        .listStyle(.insetGrouped)
        .sheet(isPresented: $showsDrawing) {
            if let layout = session.layout { DrawingViewer(layout: layout, title: session.wall.name ?? "Wall") }
        }
        .navigationTitle(session.wall.name ?? "Wall")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("View in AR") { path.append(.ar) }
                Spacer()
                Button("Verify") { path.append(.verify) }
                Button("Cut list") { path.append(.cutList) }.fontWeight(.semibold)
            }
        }
        .hidesTabBar()
        .sensoryFeedback(.selection, trigger: session.styleKind)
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

/// Layout problems and the alternatives that avoid them.
private struct IssuesView: View {
    @Environment(DesignSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let layout = session.layout {
                Section("Found") {
                    ForEach(Array(layout.issues.enumerated()), id: \.offset) { _, issue in
                        Label(issue.message, systemImage: issue.severity == .info ? "info.circle" : "exclamationmark.triangle.fill")
                            .foregroundStyle(issue.severity == .info ? Color.secondary : Theme.warning)
                            .font(.subheadline)
                    }
                }
                let problems = layout.issues.filter { $0.severity >= .warning }.count
                let options = session.alternatives.sorted { warnings($0.layout) < warnings($1.layout) }
                if problems > 0, !options.isEmpty {
                    Section {
                        ForEach(Array(options.enumerated()), id: \.offset) { _, alt in
                            Button {
                                session.apply(alt)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(alt.label).foregroundStyle(.primary)
                                    Spacer()
                                    let w = warnings(alt.layout)
                                    Text(w == 0 ? "No problems" : "\(w) problem\(w == 1 ? "" : "s")")
                                        .font(.footnote).foregroundStyle(w == 0 ? Theme.good : Theme.warning)
                                }
                            }
                        }
                    } header: {
                        Text("Try instead")
                    } footer: {
                        Text("Tap one to use it. You can change it again afterwards.")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Layout check")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func warnings(_ l: WallLayout) -> Int { l.issues.filter { $0.severity >= .warning }.count }
}

private struct CountRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var body: some View {
        Stepper(value: $value, in: range) {
            LabeledContent(title) { Text("\(value)").monospacedDigit().foregroundStyle(.primary) }
        }
        .sensoryFeedback(.selection, trigger: value)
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
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) { Text(value.formattedInches(denominator: 4)).monospacedDigit().foregroundStyle(.primary) }
            Slider(value: Binding(get: { value.inches }, set: { value = .inches(($0 * 4).rounded() / 4) }), in: range)
                .accessibilityLabel(title).accessibilityValue(value.formattedInches(denominator: 4))
        }
    }
}
