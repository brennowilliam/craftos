import SwiftUI

/// Controls over the camera. Takes plain values, so it can be checked without a camera.
struct ARHUD: View {
    /// 1-based step and how many there are; nil once the wall is placed.
    var step: Int?
    var stepCount = 4
    var instruction: String
    /// Size measured in AR, e.g. 8' 2" × 7' 11".
    var size: String?
    var canFixWidth = false
    /// Offers the AR width for a wall whose size was already known.
    var arWidth: String?
    var skipTitle: String?
    var isPlaced = false
    var placedFromScan = false
    var hasScan = false
    @Binding var outletMode: Bool
    @Binding var savesPhotos: Bool
    @Binding var showsDetails: Bool
    var status = ""
    var onAdd: () -> Void = {}
    var onSkip: () -> Void = {}
    var onReset: () -> Void = {}
    var onUseScan: () -> Void = {}
    var onFixWidth: () -> Void = {}
    var onUseARWidth: () -> Void = {}
    var onDetect: () -> Void = {}

    private static let names = ["Left edge", "Right edge", "Floor line", "Ceiling line"]

    var body: some View {
        VStack(spacing: 10) {
            guide
            if savesPhotos {
                Label("Saving debug photos of this room", systemImage: "record.circle").font(.footnote.weight(.semibold))
                    .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7).background(.red, in: .capsule)
            }
            Spacer()
            if showsDetails {
                Text(status).font(.caption2.monospaced()).padding(8).background(.ultraThinMaterial, in: .rect(cornerRadius: 8))
            }
            controls
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(.snappy, value: step)
        .animation(.snappy, value: showsDetails)
        .sensoryFeedback(trigger: step) { old, new in
            if new == nil { return .success }
            return (new ?? 0) > (old ?? 0) ? .impact(weight: .medium) : nil
        }
    }

    private var guide: some View {
        VStack(spacing: 8) {
            if let step {
                HStack(spacing: 5) {
                    ForEach(1...stepCount, id: \.self) { n in
                        Capsule().fill(n <= step ? Color.white : .white.opacity(0.3)).frame(height: 4)
                    }
                }
                .accessibilityHidden(true)
                Text("\(step) of \(stepCount) · \(Self.names[step - 1])").font(.headline)
            }
            Text(instruction).font(.subheadline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
        .environment(\.colorScheme, .dark)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if let size {
                Text(size).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit().hudPill()
            }
            if canFixWidth {
                Button(action: onFixWidth) { Label("Wrong size? Enter the real width", systemImage: "ruler") }.buttonStyle(PrimaryButtonStyle.overCamera)
            }
            if let arWidth {
                Button("Use AR width \(arWidth)", action: onUseARWidth).font(.subheadline.weight(.semibold)).hudPill()
            }
            // Above Add point, which must not move under a finger that taps twice.
            if let skipTitle { Button(skipTitle, action: onSkip).font(.subheadline.weight(.semibold)).hudPill() }
            if step != nil {
                Button(action: onAdd) { Label("Add point", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle.overCamera)
            }
            HStack(spacing: 10) {
                Button(placedFromScan ? "Measure it again" : "Reset", action: onReset).hudPill()
                if hasScan && !placedFromScan { Button("Use scan", action: onUseScan).hudPill() }
                if isPlaced {
                    Button { outletMode.toggle() } label: { Label("Outlets", systemImage: outletMode ? "checkmark.circle.fill" : "poweroutlet.type.b") }
                        .hudPill().accessibilityHint("Then tap each outlet on the wall")
                    if OutletDetector.shared.isAvailable { Button("Detect", action: onDetect).hudPill() }
                }
                Spacer()
                Menu {
                    Toggle("Show AR details", isOn: $showsDetails)
                    Toggle("Save debug photos", isOn: $savesPhotos)
                } label: { Image(systemName: "info.circle").accessibilityLabel("AR details and debug photos") }
                    .hudPill()
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
        }
        .tint(.white).foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

#if targetEnvironment(simulator)
/// Stand-in for the camera, to check the controls on a Mac.
struct ARHUDSample: View {
    @State private var step: Int? = 1
    @State private var outlets = false
    @State private var photos = false
    @State private var details = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.78), Color(white: 0.62)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if step != nil { CrosshairSample().ignoresSafeArea() }
            ARHUD(step: step, instruction: step == nil ? "The blue outline is the measured wall." : "Put the crosshair on the wall's edge, then tap Add point.",
                  size: step == nil ? "8' 2\" × 7' 11\"" : nil, canFixWidth: step == nil,
                  skipTitle: step == 4 ? "Skip: keep 8' 0\" high" : nil, isPlaced: step == nil,
                  outletMode: $outlets, savesPhotos: $photos, showsDetails: $details, status: "Sample: the simulator has no camera",
                  onAdd: { step = step.flatMap { $0 < 4 ? $0 + 1 : nil } }, onSkip: { step = nil }, onReset: { step = 1 })
        }
    }
}

private struct CrosshairSample: UIViewRepresentable {
    func makeUIView(context: Context) -> CrosshairView {
        let v = CrosshairView(frame: .zero)
        v.show("Width 8' 2\" · 7' 4\" away", good: true)
        return v
    }
    func updateUIView(_ v: CrosshairView, context: Context) {}
}
#endif
