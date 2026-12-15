import SwiftUI
import CraftCore
import WallPanelEngine

struct HomeView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacing) {
                header
                if let layout = session.recentLayout { recentWall(layout) }
                VStack(spacing: 12) {
                    ActionCard(title: "Measure one wall", detail: "Aim at its edges with the camera", icon: "viewfinder") {
                        DebugLog.write("one wall by tapping")
                        session.startTappedWall()
                        path += [.design, .ar]
                    }
                    ActionCard(title: "Scan a room", detail: RoomScanScreen.isSupported ? "Walk around and capture every wall" : "Needs an iPhone or iPad Pro with LiDAR",
                               icon: "cube.transparent") { path.append(.scan) }
                        .disabled(!RoomScanScreen.isSupported)
                        .opacity(RoomScanScreen.isSupported ? 1 : 0.55)
                    ActionCard(title: "Enter size by hand", detail: "Type your tape or laser numbers", icon: "ruler") { path.append(.manual) }
                }
                .padding(.horizontal, Theme.padding)
                VStack(spacing: 4) {
                    Button { session.loadDemoWall(); path.append(.design) } label: { Label("Try a demo wall", systemImage: "sparkles").padding(10) }
                        .fontWeight(.semibold)
                    Button { path.append(.arCheck) } label: { Label("Check AR on this phone", systemImage: "stethoscope").padding(10) }
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .padding(.bottom, 24)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            // Back at the start: stop the camera and drop the last scan's positions.
            session.scannedPlacements = [:]
            #if !targetEnvironment(simulator)
            ARHub.shared.pause()
            #endif
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Wall Designer").font(.system(.largeTitle, design: .rounded, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("Design the trim, see it on the wall, get the cut list.")
                .font(.body).opacity(0.85)
        }
        .foregroundStyle(Theme.cream)
        .padding(.horizontal, 20).padding(.top, 190).padding(.bottom, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { HeaderPattern().accessibilityHidden(true) }
        .clipShape(.rect(bottomLeadingRadius: 28, bottomTrailingRadius: 28))
    }

    private func recentWall(_ layout: WallLayout) -> some View {
        Button { path.append(.design) } label: {
            HStack(spacing: 14) {
                ElevationView(layout: layout).frame(width: 92, height: 66)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Continue").font(.caption.weight(.semibold)).foregroundStyle(Theme.wood)
                    Text(session.wall.name ?? "Wall").font(.headline).foregroundStyle(Color.primary)
                    Text(session.wall.sizeText).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .padding(14)
        }
        .buttonStyle(CardButtonStyle())
        .padding(.horizontal, Theme.padding)
    }
}

extension WallSpec {
    var sizeText: String {
        "\(width.value.formattedFeetInches(denominator: 4)) × \(height.value.formattedFeetInches(denominator: 4))"
    }
}

private struct ActionCard: View {
    let title: String
    let detail: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2).foregroundStyle(Theme.brand)
                    .frame(width: 52, height: 52)
                    .background(Theme.brand.opacity(0.1), in: .rect(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Color.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .padding(14)
        }
        .buttonStyle(CardButtonStyle())
    }
}

/// Quiet board and batten behind the app name.
private struct HeaderPattern: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.wall))
            let t: CGFloat = 13, step = (size.width + t) / 5
            var boards = Path()
            for i in 1..<5 { boards.addRect(CGRect(x: CGFloat(i) * step - t, y: 0, width: t, height: size.height)) }
            boards.addRect(CGRect(x: 0, y: size.height * 0.36, width: size.width, height: t))
            ctx.fill(boards, with: .color(.white.opacity(0.07)))
        }
    }
}
