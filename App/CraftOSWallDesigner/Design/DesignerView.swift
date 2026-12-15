import SwiftUI
import CraftCore
import WallPanelEngine

struct DesignerView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session
    @State private var fixes = 0

    var body: some View {
        @Bindable var s = session
        ScrollView {
            VStack(spacing: 22) {
                preview
                if let layout = session.layout, !layout.issues.isEmpty { IssueBanners(layout: layout, fixes: $fixes) }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Style").font(.headline).padding(.leading, 4)
                    HStack(spacing: 12) {
                        ForEach(StyleKind.allCases) { kind in
                            StyleTile(kind: kind, isSelected: session.styleKind == kind) {
                                withAnimation(.snappy) { session.styleKind = kind }
                            }
                        }
                    }
                }
                layoutCard
                Card(title: "Height") {
                    Toggle("Full height", isOn: Binding(
                        get: { session.extent.top == nil },
                        set: { on in withAnimation(.snappy) { session.extent.top = on ? nil : .inches(36) } }))
                    if session.extent.top != nil {
                        Divider()
                        InchSlider(title: "Top at", value: Binding(get: { session.extent.top ?? .inches(36) }, set: { session.extent.top = $0 }),
                                   range: 24...72)
                    }
                    Divider()
                    InchSlider(title: "Baseboard", value: $s.extent.bottom, range: 0...10)
                }
                outletsCard
            }
            .padding(Theme.padding)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) { actionBar }
        .navigationTitle(session.wall.name ?? "Design")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.brand)
        .sensoryFeedback(.selection, trigger: session.styleKind)
        .sensoryFeedback(.success, trigger: fixes)
    }

    @ViewBuilder private var preview: some View {
        switch session.layoutResult {
        case .success(let layout):
            VStack(spacing: 14) {
                ElevationView(layout: layout)
                    .clipShape(.rect(cornerRadius: 8))
                    .frame(maxWidth: .infinity, maxHeight: 300)
                    .accessibilityLabel("Drawing of the wall with its trim")
                VStack(spacing: 4) {
                    Text(session.wall.sizeText).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
                    Text(summaryLine(layout)).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .contentTransition(.numericText())
                }
                Button { path.append(.verify) } label: { ReadinessBadge(readiness: layout.readiness) }
                    .buttonStyle(.plain)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .cardBackground()
        case .failure(let error):
            Card { Label(String(describing: error), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
        }
    }

    private var layoutCard: some View {
        @Bindable var s = session
        return Card(title: "Layout") {
            switch session.styleKind {
            case .boardAndBatten:
                CountRow(title: "Columns", value: Binding(
                    get: { session.boardAndBatten.columns ?? 6 },
                    set: { session.boardAndBatten.columns = $0; session.boardAndBatten.targetSpacing = nil }), range: 1...30)
                Divider()
                CountRow(title: "Rows", value: $s.boardAndBatten.rows, range: 1...8)
                Divider()
                ProfilePicker(title: "Battens", profile: $s.boardAndBatten.battenProfile)
                Divider()
                Toggle("Baseboard is the bottom rail", isOn: Binding(
                    get: { !session.boardAndBatten.bottomRail }, set: { session.boardAndBatten.bottomRail = !$0 }))
            case .pictureFrame:
                CountRow(title: "Rows", value: $s.pictureFrame.rows, range: 1...4)
                Divider()
                InchSlider(title: "Frame width", value: $s.pictureFrame.targetFrameWidth, range: 12...60)
                Divider()
                InchSlider(title: "Margin", value: $s.pictureFrame.margin, range: 1...8)
                Divider()
                ProfilePicker(title: "Molding", profile: $s.pictureFrame.profile)
            }
        }
    }

    private var outletsCard: some View {
        Card(title: "Outlets and switches") {
            ForEach(session.wall.obstructions, id: \.id) { o in
                HStack {
                    Image(systemName: o.kind == .lightSwitch ? "lightswitch.on" : "poweroutlet.type.b").foregroundStyle(Theme.wood).frame(width: 28)
                    VStack(alignment: .leading) {
                        Text("\(o.kind == .lightSwitch ? "Switch" : "Outlet") \(o.id)")
                        Text("\(o.centerX.formattedInches(denominator: 4)) from left, \(o.centerY.formattedInches(denominator: 4)) up")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !o.confirmed {
                        Button("Keep") { session.confirmObstruction(o.id, keep: true) }.buttonStyle(.bordered)
                    }
                    Button(role: .destructive) { session.confirmObstruction(o.id, keep: false) } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Remove")
                }
                Divider()
            }
            Text("Add them in the AR preview by tapping each one on the wall.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button { path.append(.ar) } label: { Label("See on wall", systemImage: "arkit") }.buttonStyle(PrimaryButtonStyle())
            Button("Verify") { path.append(.verify) }.buttonStyle(SecondaryButtonStyle())
            Button("Cut list") { path.append(.cutList) }.buttonStyle(SecondaryButtonStyle())
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Theme.padding).padding(.top, 12).padding(.bottom, 6)
        .background(.bar)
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

/// Layout problems, with the best alternative one tap away.
private struct IssueBanners: View {
    let layout: WallLayout
    @Environment(DesignSession.self) private var session
    @Binding var fixes: Int

    var body: some View {
        let problems = layout.issues.filter { $0.severity >= .warning }
        let notes = layout.issues.filter { $0.severity == .info }
        let options = problems.isEmpty ? [] : session.alternatives.filter { warnings($0.layout) < problems.count }
            .sorted { warnings($0.layout) < warnings($1.layout) }
        VStack(spacing: 10) {
            if !problems.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(problems.enumerated()), id: \.offset) { _, issue in
                        Label(issue.message, systemImage: "exclamationmark.triangle.fill").font(.subheadline)
                    }
                    if let best = options.first {
                        HStack {
                            Button("Fix it") { withAnimation(.snappy) { session.apply(best) }; fixes += 1 }
                                .buttonStyle(.borderedProminent).fontWeight(.semibold).foregroundStyle(Theme.onBrand)
                            Text(best.label).font(.footnote).foregroundStyle(Color.primary.opacity(0.7))
                            Spacer()
                            if options.count > 1 {
                                Menu("More") {
                                    ForEach(Array(options.dropFirst().enumerated()), id: \.offset) { _, alt in
                                        Button(alt.label) { withAnimation(.snappy) { session.apply(alt) }; fixes += 1 }
                                    }
                                }
                                .font(.footnote.weight(.semibold))
                            }
                        }
                    }
                }
                .foregroundStyle(Theme.warning)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.warning.opacity(0.1), in: .rect(cornerRadius: Theme.radius))
            }
            ForEach(Array(notes.enumerated()), id: \.offset) { _, issue in
                Label(issue.message, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
        }
    }

    private func warnings(_ l: WallLayout) -> Int { l.issues.filter { $0.severity >= .warning }.count }
}

private struct StyleTile: View {
    let kind: StyleKind
    let isSelected: Bool
    let action: () -> Void

    /// Small sample walls, laid out once by the real engine.
    private static let samples: [StyleKind: WallLayout] = {
        let wall = WallSpec(width: .scanned(.inches(120)), height: .scanned(.inches(72)))
        let styles: [StyleKind: PanelStyle] = [
            .boardAndBatten: .boardAndBatten(BoardAndBattenOptions(columns: 4, rows: 2, battenProfile: .oneByFour, railProfile: .oneBySix)),
            .pictureFrame: .pictureFrame(PictureFrameOptions(profile: .oneByThree, rows: 1, targetFrameWidth: .inches(30), margin: .inches(7)))]
        return styles.compactMapValues { try? WallPanelEngine.layout(WallDesignRequest(wall: wall, extent: TreatmentExtent(bottom: .zero), style: $0)) }
    }()

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                if let layout = Self.samples[kind] { ElevationView(layout: layout).clipShape(.rect(cornerRadius: 8)) }
                HStack(spacing: 5) {
                    if isSelected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.brand) }
                    Text(kind.rawValue).lineLimit(1).minimumScaleFactor(0.7)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CardButtonStyle())
        .overlay { RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.brand, lineWidth: isSelected ? 2.5 : 0) }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct CountRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var body: some View {
        Stepper(value: $value.animation(.snappy), in: range) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value)").font(.body.weight(.semibold).monospacedDigit()).contentTransition(.numericText()).padding(.trailing, 8)
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}

struct ReadinessBadge: View {
    let readiness: Readiness
    var body: some View {
        let ready = readiness.level == .cutReady
        let color = ready ? Theme.good : Theme.warning
        Label(ready ? "Cut-ready" : "Concept · \(readiness.needsVerification.count) to verify before cutting",
              systemImage: ready ? "checkmark.seal.fill" : "pencil.and.ruler.fill")
            .font(.footnote.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(color.opacity(0.12), in: .capsule)
    }
}

struct ProfilePicker: View {
    let title: String
    @Binding var profile: TrimProfile
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Picker(title, selection: $profile) {
                ForEach(TrimProfile.presets, id: \.self) { Text($0.name).tag($0) }
            }
            .labelsHidden()
        }
    }
}

/// Slider in 1/4" steps showing carpenter notation.
struct InchSlider: View {
    let title: String
    @Binding var value: Length
    let range: ClosedRange<Double>
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(title); Spacer(); Text(value.formattedInches(denominator: 4)).font(.body.weight(.semibold).monospacedDigit()) }
            Slider(value: Binding(get: { value.inches }, set: { value = .inches(($0 * 4).rounded() / 4) }), in: range)
                .accessibilityLabel(title).accessibilityValue(value.formattedInches(denominator: 4))
        }
    }
}
