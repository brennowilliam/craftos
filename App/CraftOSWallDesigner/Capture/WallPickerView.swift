import SwiftUI
import CraftCore

struct WallPickerView: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(session.walls, id: \.id) { wall in
                    Button {
                        session.select(wall)
                        path.append(.design)
                    } label: {
                        HStack(spacing: 14) {
                            RoundedRectangle(cornerRadius: 4).fill(Theme.wall)
                                .aspectRatio(wall.width.value / wall.height.value, contentMode: .fit)
                                .frame(width: 64, height: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(wall.name ?? wall.id).font(.headline).foregroundStyle(Color.primary)
                                Text(wall.sizeText).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                if !wall.openings.isEmpty {
                                    Text(wall.openings.map { $0.kind.rawValue.capitalized }.joined(separator: ", "))
                                        .font(.caption).foregroundStyle(Theme.wood)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }
                        .padding(14)
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
            .padding(Theme.padding)
        }
        .screenBackground()
        .navigationTitle("Pick a wall")
    }
}
