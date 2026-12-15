import SwiftUI
import CraftCore
import WallPanelEngine

struct JobsListView: View {
    @Binding var path: [Route]
    let capture: (CaptureMethod, UUID?) -> Void
    @Environment(JobStore.self) private var store
    @State private var creating = false
    @State private var search = ""

    private var jobs: [Job] {
        guard !search.isEmpty else { return store.jobs }
        return store.jobs.filter { "\($0.title) \($0.customer) \($0.address)".localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            ForEach(jobs) { job in
                NavigationLink(value: Route.job(job.id)) { JobRow(job: job) }
            }
            .onDelete { offsets in store.delete(offsets.map { jobs[$0].id }) }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if store.jobs.isEmpty {
                ContentUnavailableView {
                    Label("No jobs yet", systemImage: "folder")
                } description: {
                    Text("Create a job for each customer, then measure and design their walls.")
                } actions: {
                    Button("New job") { creating = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .searchable(text: $search, prompt: "Customer, address or job")
        .navigationTitle("Jobs")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Label("New job", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $creating) {
            NewJobSheet { job in path = [.job(job.id)] }
        }
    }
}

struct JobRow: View {
    let job: Job

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let layout = job.walls.first?.layout {
                    ShopDrawing(layout: layout, showsDimensions: false)
                } else {
                    Image(systemName: "square.dashed").font(.title3).foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(.tertiarySystemFill))
                }
            }
            .frame(width: 64, height: 46)
            .clipShape(.rect(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color(.separator), lineWidth: 0.5) }

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(job.title).font(.body.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 6)
                    StatusBadge(text: job.status.title, color: job.status.color)
                }
                Text([job.customer, job.address].filter { !$0.isEmpty }.joined(separator: " · ").ifEmpty("No customer yet"))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Text("\(job.walls.count) wall\(job.walls.count == 1 ? "" : "s") · Updated \(job.updatedAt.formatted(.relative(presentation: .named)))")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

struct NewJobSheet: View {
    var job: Job?
    let onSave: (Job) -> Void
    @Environment(JobStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var customer = ""
    @State private var address = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Job") { TextField("e.g. Living room accent wall", text: $title) }
                Section("Customer") {
                    TextField("Name", text: $customer).textContentType(.name)
                    TextField("Address", text: $address, axis: .vertical).textContentType(.fullStreetAddress)
                }
            }
            .navigationTitle(job == nil ? "New job" : "Edit job")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(job == nil ? "Create" : "Save") {
                        if var j = job {
                            j.title = title.ifEmpty(j.title); j.customer = customer; j.address = address
                            store.update(j); onSave(j)
                        } else {
                            onSave(store.newJob(title: title, customer: customer, address: address))
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear { if let job { title = job.title; customer = job.customer; address = job.address } }
        }
        .presentationDetents([.medium, .large])
    }
}
