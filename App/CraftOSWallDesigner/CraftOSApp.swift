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
                .onAppear(perform: openDebugScreen)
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

    /// `-screen design` at launch opens a screen with the demo wall, for screenshots.
    private func openDebugScreen() {
        #if DEBUG
        guard path.isEmpty, let name = UserDefaults.standard.string(forKey: "screen") else { return }
        UserDefaults.standard.removeObject(forKey: "screen")
        session.loadDemoWall()
        if UserDefaults.standard.bool(forKey: "frames") { session.styleKind = .pictureFrame }
        let screens: [String: [Route]] = ["design": [.design], "verify": [.design, .verify], "cutList": [.design, .cutList],
                                          "ar": [.design, .ar], "manual": [.manual], "pickWall": [.pickWall], "scan": [.scan]]
        guard !Self.openedDebugScreen, let route = screens[name] else { return }
        Self.openedDebugScreen = true
        path = route
        #endif
    }
    private static var openedDebugScreen = false
}
