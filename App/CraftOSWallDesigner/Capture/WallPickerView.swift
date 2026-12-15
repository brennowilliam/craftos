import SwiftUI
import CraftCore

struct WallPickerView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session

    var body: some View {
        List {
            Section {
                ForEach(session.walls, id: \.id) { wall in
                    Button {
                        session.resetDesign()
                        session.select(wall)
                        path.append(.design)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(wall.name ?? wall.id).foregroundStyle(.primary)
                                Text(wall.sizeText).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                if !wall.openings.isEmpty {
                                    Text(wall.openings.map { $0.kind.rawValue.capitalized }.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                }
            } footer: {
                Text("Pick the wall to design. Come back for the others.")
            }
        }
        .listStyle(.insetGrouped)
        .hidesTabBar()
        .navigationTitle("Walls found")
    }
}
