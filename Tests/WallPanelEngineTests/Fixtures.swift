import CraftCore
@testable import WallPanelEngine

enum Fixtures {
    /// 10' x 8' wall, tape-verified, nothing on it.
    static func plainWall(width: Double = 120, height: Double = 96, verified: Bool = true) -> WallSpec {
        WallSpec(id: "plain",
                 width: verified ? .verified(.inches(width)) : .scanned(.inches(width)),
                 height: verified ? .verified(.inches(height)) : .scanned(.inches(height)))
    }

    /// 12' x 8' wall with a 36" x 48" window (sill at 36", left edge at 54") and 3 1/2" casing.
    static func windowWall() -> WallSpec {
        WallSpec(id: "window",
                 width: .verified(.inches(144)), height: .verified(.inches(96)),
                 openings: [Opening(id: "W1", kind: .window, x: .verified(.inches(54)), y: .verified(.inches(36)),
                                    width: .verified(.inches(36)), height: .verified(.inches(48)), casingWidth: .inches(3.5))])
    }

    static func totalLength(_ l: WallLayout) -> Double { l.pieces.reduce(0) { $0 + $1.length.inches } }
}
