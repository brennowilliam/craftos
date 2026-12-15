import SwiftUI

@main
struct CraftOSApp: App {
    @State private var session = DesignSession()
    @State private var store = JobStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(store)
                .tint(Theme.brand)
        }
    }
}

enum Route: Hashable {
    case job(UUID), scan, manual, pickWall, design, verify, ar, cutList, arCheck
}

extension Route {
    var isJob: Bool { if case .job = self { return true } else { return false } }
}

enum AppTab: Hashable { case jobs, measure, catalog, settings }

enum CaptureMethod { case camera, scan, manual }

struct RootView: View {
    @Environment(DesignSession.self) private var session
    @Environment(JobStore.self) private var store
    @State private var path: [Route] = []
    @State private var tab = AppTab.jobs

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack(path: $path) {
                JobsListView(path: $path, capture: capture)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Jobs", systemImage: "folder") }.tag(AppTab.jobs)

            NavigationStack { MeasureView(capture: capture) }
                .tabItem { Label("Measure", systemImage: "ruler") }.tag(AppTab.measure)

            NavigationStack { CatalogView() }
                .tabItem { Label("Catalog", systemImage: "books.vertical") }.tag(AppTab.catalog)

            NavigationStack { SettingsView(path: $path, tab: $tab) }
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(AppTab.settings)
        }
        .onAppear { session.cutListOptions = store.settings.cutListOptions; openDebugScreen() }
        .onChange(of: store.settings) { session.cutListOptions = store.settings.cutListOptions }
        // Every change to the open wall is saved into its job.
        .onChange(of: session.design) { store.record(session.design, in: session.jobID) }
        .onChange(of: path) { old, new in
            // Back at the job list or a job: stop the camera and drop the last scan's positions.
            if new.count < old.count, new.last?.isJob ?? true {
                session.scannedPlacements = [:]
                #if !targetEnvironment(simulator)
                ARHub.shared.pause()
                #endif
            }
        }
    }

    /// Starts measuring a new wall for `jobID`, or for a new job.
    private func capture(_ method: CaptureMethod, jobID: UUID?) {
        let id = jobID ?? store.newJob().id
        session.jobID = id
        tab = .jobs
        switch method {
        case .camera:
            DebugLog.write("one wall by tapping")
            session.startTappedWall()
            path = [.job(id), .design, .ar]
        case .scan: path = [.job(id), .scan]
        case .manual: path = [.job(id), .manual]
        }
    }

    private func destination(_ route: Route) -> some View {
        screen(route)
    }

    @ViewBuilder private func screen(_ route: Route) -> some View {
        switch route {
        case .job(let id): JobDetailView(jobID: id, path: $path, capture: capture)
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

    /// `-screen design` at launch opens a screen of the first job, for screenshots.
    private func openDebugScreen() {
        #if DEBUG
        guard path.isEmpty, let name = UserDefaults.standard.string(forKey: "screen") else { return }
        UserDefaults.standard.removeObject(forKey: "screen")
        if let t = ["measure": AppTab.measure, "catalog": .catalog, "settings": .settings][name] { tab = t; return }
        guard let job = store.jobs.first(where: { !$0.walls.isEmpty }), let wall = job.walls.first else { return }
        session.open(wall, in: job.id)
        if UserDefaults.standard.bool(forKey: "frames") { session.styleKind = .pictureFrame }
        let screens: [String: [Route]] = ["job": [], "design": [.design], "verify": [.design, .verify], "cutList": [.design, .cutList],
                                          "ar": [.design, .ar], "manual": [.manual]]
        guard let route = screens[name] else { return }
        path = [.job(job.id)] + route
        if UserDefaults.standard.bool(forKey: "pdf"), let layout = session.layout, let cuts = session.cutList {
            let sheet = ShopSheet(company: "Sample Carpentry Co.", phone: "(555) 010-0199", job: job.title, customer: job.customer,
                                  address: job.address, wall: session.wall.name ?? "Wall", style: session.styleKind.rawValue, layout: layout, cutList: cuts)
            if let url = try? ShopSheetPDF(sheet: sheet).write() {
                try? FileManager.default.removeItem(at: URL.documentsDirectory.appending(path: "shop.pdf"))
                try? FileManager.default.copyItem(at: url, to: URL.documentsDirectory.appending(path: "shop.pdf"))
            }
        }
        #endif
    }
}
