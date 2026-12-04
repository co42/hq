import CoreGraphics

/// Where over a card a dragged item drops (DESIGN.md §5, §7): right before it, onto it, or right after it.
enum DropZone {
    case before, onto, after

    enum Axis { case vertical, horizontal }

    /// Down a card, its top and bottom edges (`Metric.dropEdge` deep, a quarter at most) go before and after it; across
    /// one, its outer sixths. The rest drops onto it; a point past an edge counts as that edge's.
    static func of(_ point: CGPoint, in frame: CGRect, along axis: Axis = .vertical) -> DropZone {
        let (at, low, high, edge) = switch axis {
        case .vertical: (point.y, frame.minY, frame.maxY, min(Metric.dropEdge, frame.height / 4))
        case .horizontal: (point.x, frame.minX, frame.maxX, frame.width / 6)
        }
        if at < low + edge { return .before }
        if at > high - edge { return .after }
        return .onto
    }
}
