import Foundation
import CraftCore

/// Linear stock optimization: best-fit decreasing onto the longest stock, then each board is
/// downsized to the cheapest (or shortest, without prices) stock length that still holds its cuts.
public enum StockPacker {

    public struct PackedBoard: Hashable, Sendable {
        public var stock: StockOption
        public var labels: [String]
        public var used: Length
    }

    /// `pieces` carry the length each cut consumes (cut length plus any miter allowance).
    /// A board holding n cuts uses the sum of the cuts plus (n − 1) kerfs.
    public static func pack(_ pieces: [(label: String, consume: Length)], stock: [StockOption], kerf: Length) -> [PackedBoard] {
        guard let longest = stock.max(by: { $0.length < $1.length }) else { return [] }
        let sorted = pieces.enumerated().sorted {
            $0.element.consume != $1.element.consume ? $0.element.consume > $1.element.consume : $0.offset < $1.offset
        }.map(\.element)

        var boards: [PackedBoard] = []
        for piece in sorted {
            // Best fit: the open board with the least room left that still takes this cut.
            var bestIndex: Int?
            var bestRoom = Length(millimeters: .infinity)
            for (i, b) in boards.enumerated() {
                let room = b.stock.length - b.used - kerf
                if room >= piece.consume && room < bestRoom { bestRoom = room; bestIndex = i }
            }
            if let i = bestIndex {
                boards[i].labels.append(piece.label)
                boards[i].used += kerf + piece.consume
            } else {
                // A cut longer than any stock still gets its own board; the cut list splits such pieces beforehand.
                boards.append(PackedBoard(stock: longest, labels: [piece.label], used: piece.consume))
            }
        }

        // Downsize each board.
        let anyPrice = stock.contains { $0.unitPrice != nil }
        for i in boards.indices {
            let fits = stock.filter { $0.length >= boards[i].used }
            let choice: StockOption?
            if anyPrice {
                choice = fits.min { ($0.unitPrice ?? .infinity, $0.length) < ($1.unitPrice ?? .infinity, $1.length) }
            } else {
                choice = fits.min { $0.length < $1.length }
            }
            if let c = choice { boards[i].stock = c }
        }
        return boards
    }
}
