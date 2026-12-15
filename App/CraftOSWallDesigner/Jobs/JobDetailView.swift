import SwiftUI
import CraftCore
import WallPanelEngine
import CutList

struct JobDetailView: View {
    let jobID: UUID
    @Binding var path: [Route]
    let capture: (CaptureMethod, UUID?) -> Void
    @Environment(JobStore.self) private var store
    @Environment(DesignSession.self) private var session
    @State private var editing = false

    var body: some View {
        if let job = store.job(jobID) {
            List {
                Section {
                    LabeledContent("Customer", value: job.customer.ifEmpty("—"))
                    LabeledContent("Address", value: job.address.ifEmpty("—"))
                    Picker("Status", selection: Binding(get: { job.status }, set: { var j = job; j.status = $0; store.update(j) })) {
                        ForEach(JobStatus.allCases) { Text($0.title).tag($0) }
                    }
                    if let total = estimate(job) {
                        LabeledContent("Materials") { Text(total, format: .currency(code: "USD")).monospacedDigit() }
                    }
                }

                Section {
                    ForEach(Array(job.walls.enumerated()), id: \.element.id) { n, wall in
                        Button { open(wall, job) } label: { WallRow(design: wall, name: wall.wall.name.flatMap { $0 == "Wall" ? nil : $0 } ?? "Wall \(n + 1)") }
                            .foregroundStyle(.primary)
                    }
                    .onDelete { offsets in offsets.map { job.walls[$0].id }.forEach { store.removeWall($0, from: job.id) } }
                    Menu {
                        Button { capture(.camera, job.id) } label: { Label("Measure with the camera", systemImage: "viewfinder") }
                        Button { capture(.scan, job.id) } label: { Label("Scan the room", systemImage: "cube.transparent") }
                            .disabled(!RoomScanScreen.isSupported)
                        Button { capture(.manual, job.id) } label: { Label("Enter the size", systemImage: "keyboard") }
                    } label: {
                        Label("Add wall", systemImage: "plus")
                    }
                } header: {
                    Text("Walls")
                } footer: {
                    if job.walls.isEmpty { Text("Measure a wall with the camera, scan the room, or type the size from your tape.") }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(job.title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } } }
            .sheet(isPresented: $editing) { NewJobSheet(job: job) { _ in } }
        } else {
            ContentUnavailableView("Job deleted", systemImage: "folder.badge.minus")
        }
    }

    private func open(_ wall: WallDesign, _ job: Job) {
        session.open(wall, in: job.id)
        path.append(.design)
    }

    /// Only when every board on every wall has a price.
    private func estimate(_ job: Job) -> Double? {
        let costs = job.walls.compactMap { $0.layout.map { CutListBuilder.build($0, options: store.settings.cutListOptions).totals.materialCost } }
        guard !costs.isEmpty, costs.allSatisfy({ $0 != nil }) else { return nil }
        return costs.compactMap { $0 }.reduce(0, +)
    }
}

private struct WallRow: View {
    let design: WallDesign
    let name: String

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let layout = design.layout { ShopDrawing(layout: layout, showsDimensions: false) } else { Color(.tertiarySystemFill) }
            }
            .frame(width: 72, height: 52).clipShape(.rect(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color(.separator), lineWidth: 0.5) }
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.body.weight(.semibold))
                Text(design.wall.sizeText).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                Text(design.style.rawValue).font(.footnote).foregroundStyle(.secondary)
                if let layout = design.layout { ReadinessBadge(readiness: layout.readiness) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
    }
}

struct ReadinessBadge: View {
    let readiness: Readiness
    var body: some View {
        if readiness.level == .cutReady {
            StatusBadge(text: "Verified", color: Theme.good)
        } else {
            StatusBadge(text: "Concept · \(readiness.needsVerification.count) to verify", color: Theme.warning)
        }
    }
}

/// Start a measurement without opening a job first; it creates one.
struct MeasureView: View {
    let capture: (CaptureMethod, UUID?) -> Void

    var body: some View {
        List {
            Section {
                row("Measure with the camera", "Aim at the wall's edges, like Apple's Measure app", "viewfinder") { capture(.camera, nil) }
                row("Scan the room", RoomScanScreen.isSupported ? "Walk around to capture every wall" : "Needs an iPhone or iPad Pro with LiDAR",
                    "cube.transparent") { capture(.scan, nil) }
                    .disabled(!RoomScanScreen.isSupported)
                row("Enter the size", "Type numbers from your tape or laser", "keyboard") { capture(.manual, nil) }
            } footer: {
                Text("Each measurement starts a new job. To add a wall to an existing job, open the job.")
            }
            Section {
                NavigationLink { ARCheckRoute() } label: { Label("Check AR on this phone", systemImage: "stethoscope") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Measure")
    }

    private func row(_ title: String, _ detail: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title3).foregroundStyle(Theme.brand).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct ARCheckRoute: View {
    var body: some View {
        #if targetEnvironment(simulator)
        Text("AR needs a device.")
        #else
        ARCheckScreen()
        #endif
    }
}
