/// The row the keyboard is on in the panel's list (PLAN.md §3.1, step 6.1):
/// ↑ and ↓ move it, and when the rows change it stays on its row, or goes
/// to the row that took its place.
///
/// Pure functions, generic over the rows' identifiers: the panel keeps the
/// selection in its own state and lists rows that are not tasks (the
/// "Completed" title). A task has one identifier among the open rows and
/// another among the completed ones, so that a ticked task leaves the
/// selection where it was instead of taking it along to "Completed".
public enum RowSelection {
    /// The way an arrow key moves the selection.
    public enum Direction: Sendable {
        case up, down
    }

    /// The row above or below `current` in `rows`.
    ///
    /// The selection stops at the first and the last row: it does not wrap
    /// around. With no row selected, or one that `rows` no longer lists, ↓
    /// selects the first row and ↑ the last, as in a list of the Finder.
    public static func move<ID: Hashable>(_ direction: Direction, from current: ID?, in rows: [ID]) -> ID? {
        guard let current, let index = rows.firstIndex(of: current) else {
            return direction == .down ? rows.first : rows.last
        }
        switch direction {
        case .up:
            return rows[max(index - 1, rows.startIndex)]
        case .down:
            return rows[min(index + 1, rows.endIndex - 1)]
        }
    }

    /// The row to select once the rows went from `old` to `new`.
    ///
    /// `current` when `new` still lists it, wherever it moved. Otherwise the
    /// first row that came after it in `old` and is still listed, which is
    /// the row that took its place on screen; failing that, the nearest one
    /// before it. When none of those is left (a new day replaced every
    /// task), the first row. With nothing selected, nothing is.
    public static func keep<ID: Hashable>(_ current: ID?, from old: [ID], to new: [ID]) -> ID? {
        guard let current else { return nil }
        if new.contains(current) { return current }
        let listed = Set(new)
        guard let index = old.firstIndex(of: current) else { return new.first }
        return old[(index + 1)...].first(where: listed.contains)
            ?? old[..<index].last(where: listed.contains)
            ?? new.first
    }
}
