import Foundation

/// An axis-aligned rectangle in wall coordinates: origin at the wall's bottom-left
/// corner (floor level), x to the right, y up, as seen facing the wall.
public struct Rect: Hashable, Codable, Sendable {
    public var x: Length
    public var y: Length
    public var width: Length
    public var height: Length

    public init(x: Length, y: Length, width: Length, height: Length) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var minX: Length { x }
    public var minY: Length { y }
    public var maxX: Length { x + width }
    public var maxY: Length { y + height }
    public var midX: Length { x + width / 2 }
    public var midY: Length { y + height / 2 }
    public var xRange: Interval { Interval(minX, maxX) }
    public var yRange: Interval { Interval(minY, maxY) }
    public var isEmpty: Bool { width.millimeters <= Length.epsilon || height.millimeters <= Length.epsilon }
    public var area: Double { width.millimeters * height.millimeters }

    public func insetBy(dx: Length, dy: Length) -> Rect {
        Rect(x: x + dx, y: y + dy, width: width - dx * 2, height: height - dy * 2)
    }

    public func expanded(left: Length, right: Length, bottom: Length, top: Length) -> Rect {
        Rect(x: x - left, y: y - bottom, width: width + left + right, height: height + bottom + top)
    }

    /// True if the interiors overlap (touching edges do not count).
    public func intersects(_ o: Rect) -> Bool {
        xRange.overlaps(o.xRange) && yRange.overlaps(o.yRange)
    }

    public func intersection(_ o: Rect) -> Rect? {
        guard let xi = xRange.intersection(o.xRange), let yi = yRange.intersection(o.yRange) else { return nil }
        return Rect(x: xi.lower, y: yi.lower, width: xi.length, height: yi.length)
    }

    public func contains(_ o: Rect) -> Bool {
        o.minX >= minX - .mm(Length.epsilon) && o.maxX <= maxX + .mm(Length.epsilon)
            && o.minY >= minY - .mm(Length.epsilon) && o.maxY <= maxY + .mm(Length.epsilon)
    }

    public func contains(x px: Length, y py: Length) -> Bool {
        px > minX && px < maxX && py > minY && py < maxY
    }
}

/// A closed interval on one axis.
public struct Interval: Hashable, Codable, Sendable {
    public var lower: Length
    public var upper: Length

    public init(_ lower: Length, _ upper: Length) {
        self.lower = lower; self.upper = upper
    }

    public var length: Length { upper - lower }

    /// Interior overlap, ignoring overlaps thinner than the geometry epsilon.
    public func overlaps(_ o: Interval) -> Bool {
        min(upper, o.upper).millimeters - max(lower, o.lower).millimeters > Length.epsilon
    }

    public func intersection(_ o: Interval) -> Interval? {
        let lo = max(lower, o.lower), hi = min(upper, o.upper)
        return hi.millimeters - lo.millimeters > Length.epsilon ? Interval(lo, hi) : nil
    }

    /// Gap between two non-overlapping intervals (zero if they overlap or touch).
    public func gap(to o: Interval) -> Length {
        if o.lower >= upper { return o.lower - upper }
        if lower >= o.upper { return lower - o.upper }
        return .zero
    }

    /// This interval with every `cut` removed, in ascending order.
    public func subtracting(_ cuts: [Interval]) -> [Interval] {
        var pieces = [self]
        for cut in cuts {
            pieces = pieces.flatMap { p -> [Interval] in
                guard p.overlaps(cut) else { return [p] }
                var out: [Interval] = []
                if cut.lower.millimeters - p.lower.millimeters > Length.epsilon { out.append(Interval(p.lower, cut.lower)) }
                if p.upper.millimeters - cut.upper.millimeters > Length.epsilon { out.append(Interval(cut.upper, p.upper)) }
                return out
            }
        }
        return pieces.sorted { $0.lower < $1.lower }
    }
}
