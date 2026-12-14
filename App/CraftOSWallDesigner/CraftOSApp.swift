import SwiftUI

@main
struct CraftOSApp: App {
    @State private var session = DesignSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
        }
    }
}

enum Route: Hashable {
    case scan, manual, pickWall, design, verify, ar, cutList, arCheck
}

struct RootView: View {
    @Environment(DesignSession.self) private var session
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(path: $path)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .scan: RoomScanScreen(path: $path)
                    case .manual: ManualWallForm(path: $path)
                    case .pickWall: WallPickerView(path: $path)
                    case .design: DesignerView(path: $path)
                    case .verify: VerifyView()
                    case .ar: ARWallPreviewScreen()
                    case .cutList: CutListView()
                    case .arCheck:
                        #if targetEnvironment(simulator)
                        Text("AR needs a device.")
                        #else
                        ARCheckScreen()
                        #endif
                    }
                }
        }
    }
}

struct HomeView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Wall Designer").font(.largeTitle.bold())
                    Text("Scan a wall, lay out board and batten or picture-frame molding, see it in AR, get a cut list.")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
            Section("Start") {
                Button {
                    DebugLog.write("one wall by tapping")
                    session.startTappedWall()
                    path += [.design, .ar]
                } label: {
                    Label("Measure one wall (tap its corners)", systemImage: "hand.tap")
                }
                Button {
                    path.append(.scan)
                } label: {
                    Label("Scan a room (LiDAR)", systemImage: "camera.metering.matrix")
                }
                .disabled(!RoomScanScreen.isSupported)
                Button {
                    path.append(.manual)
                } label: {
                    Label("Enter wall size by hand", systemImage: "ruler")
                }
                Button {
                    session.loadDemoWall()
                    path.append(.design)
                } label: {
                    Label("Try a demo wall", systemImage: "sparkles")
                }
            }
            Section("Trouble with AR?") {
                Button { path.append(.arCheck) } label: { Label("Check AR on this phone", systemImage: "stethoscope") }
            }
            if !RoomScanScreen.isSupported {
                Section {
                    Text("Room scanning needs an iPhone or iPad Pro with LiDAR. You can still enter a wall by hand.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            // Back at the start: stop the camera and drop the last scan's positions.
            session.scannedPlacements = [:]
            #if !targetEnvironment(simulator)
            ARHub.shared.pause()
            #endif
        }
    }
}
