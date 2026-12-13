import SwiftUI
import CraftCore

struct WallPickerView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session

    var body: some View {
        List(session.walls, id: \.id) { wall in
            Button {
                session.select(wall)
                path.append(.design)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(wall.name ?? wall.id).font(.headline)
                    Text("\(wall.width.value.formattedFeetInches(denominator: 4)) × \(wall.height.value.formattedFeetInches(denominator: 4))")
                    if !wall.openings.isEmpty {
                        Text(wall.openings.map { $0.kind.rawValue }.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Pick a wall")
    }
}
