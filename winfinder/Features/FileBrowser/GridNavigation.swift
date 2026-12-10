import Foundation

/// Index arithmetic for keyboard navigation in a grid laid out row by row.
nonisolated enum GridNavigation {
    /// How many cells fit per row in a SwiftUI adaptive grid of the given width.
    static func columnCount(width: CGFloat, minimumCellWidth: CGFloat, spacing: CGFloat, padding: CGFloat) -> Int {
        let available = width - padding * 2
        guard available > 0, minimumCellWidth > 0 else { return 1 }
        return max(1, Int(((available + spacing) / (minimumCellWidth + spacing)).rounded(.down)))
    }

    /// The index after moving `rows` rows (negative is up) from `current`. With
    /// no current item, moving down starts at the first and up at the last. A
    /// move past the last row lands on the last item, as in Finder; a move above
    /// the first row stays put.
    static func index(movingRows rows: Int, from current: Int?, columns: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else { return rows > 0 ? 0 : count - 1 }
        let target = current + rows * max(columns, 1)
        if target < 0 { return current }
        return min(target, count - 1)
    }

    /// The index after moving `offset` items in reading order, clamped to the list.
    static func index(moving offset: Int, from current: Int?, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else { return offset > 0 ? 0 : count - 1 }
        return min(max(current + offset, 0), count - 1)
    }
}
