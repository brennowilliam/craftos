import Foundation
import simd
import CraftCore
#if canImport(RoomPlan)
import RoomPlan

/// Converts a RoomPlan scan into WallSpecs in CraftOS wall coordinates
/// (origin bottom-left at the floor, x right, y up, as seen from inside the room).
/// Every value is marked as a LiDAR measurement: good for design and quantities, not for cutting.
enum RoomPlanImport {

    static func walls(from room: CapturedRoom) -> [WallSpec] {
        let center = roomCenter(room)
        let cutouts = room.doors + room.windows + room.openings
        return room.walls.enumerated().map { index, wall in
            let w = Double(wall.dimensions.x), h = Double(wall.dimensions.y)
            let inverse = wall.transform.inverse
            let wallPos = SIMD3<Float>(wall.transform.columns.3.x, wall.transform.columns.3.y, wall.transform.columns.3.z)
            let normal = SIMD3<Float>(wall.transform.columns.2.x, wall.transform.columns.2.y, wall.transform.columns.2.z)
            // Local +z should face the viewer inside the room; otherwise left and right are swapped.
            let mirrored = simd_dot(normal, center - wallPos) < 0

            var openings: [Opening] = []
            for (n, c) in cutouts.enumerated() where belongs(c, to: wall, inverse: inverse) {
                let local = inverse * c.transform.columns.3
                let ow = Double(c.dimensions.x), oh = Double(c.dimensions.y)
                var left = Double(local.x) + w / 2 - ow / 2
                if mirrored { left = w - left - ow }
                let bottom = max(0, Double(local.y) + h / 2 - oh / 2)
                let kind: Opening.Kind
                switch c.category {
                case .door: kind = .door
                case .window: kind = .window
                default: kind = .opening
                }
                openings.append(Opening(
                    id: "\(kind.rawValue.prefix(1).uppercased())\(n + 1)", kind: kind,
                    x: .scanned(.meters(max(0, left))), y: .scanned(.meters(bottom < 0.03 ? 0 : bottom)),
                    width: .scanned(.meters(ow)), height: .scanned(.meters(oh)),
                    // Scans do not see casing; assume a common 2 1/4" until the user edits it.
                    casingWidth: .inches(2.25)))
            }
            return WallSpec(id: "wall-\(index + 1)", name: "Wall \(index + 1)",
                            width: .scanned(.meters(w)), height: .scanned(.meters(h)), openings: openings)
        }
    }

    static func belongs(_ c: CapturedRoom.Surface, to wall: CapturedRoom.Surface, inverse: simd_float4x4) -> Bool {
        if let parent = c.parentIdentifier { return parent == wall.identifier }
        let local = inverse * c.transform.columns.3
        return abs(local.z) < 0.3 && abs(local.x) < wall.dimensions.x / 2 + 0.05
    }

    static func roomCenter(_ room: CapturedRoom) -> SIMD3<Float> {
        guard !room.walls.isEmpty else { return .zero }
        let sum = room.walls.reduce(SIMD3<Float>.zero) {
            $0 + SIMD3<Float>($1.transform.columns.3.x, $1.transform.columns.3.y, $1.transform.columns.3.z)
        }
        return sum / Float(room.walls.count)
    }
}
#endif
