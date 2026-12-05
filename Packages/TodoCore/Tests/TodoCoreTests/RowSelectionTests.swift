import Testing
@testable import TodoCore

@Suite("RowSelection")
struct RowSelectionTests {

    // MARK: Arrow keys

    @Test("↓ and ↑ select the next and the previous row")
    func movesOneRow() {
        let rows = ["A", "B", "C"]
        #expect(RowSelection.move(.down, from: "A", in: rows) == "B")
        #expect(RowSelection.move(.down, from: "B", in: rows) == "C")
        #expect(RowSelection.move(.up, from: "C", in: rows) == "B")
        #expect(RowSelection.move(.up, from: "B", in: rows) == "A")
    }

    @Test("The selection stops at the first and the last row")
    func stopsAtTheEnds() {
        let rows = ["A", "B", "C"]
        #expect(RowSelection.move(.up, from: "A", in: rows) == "A")
        #expect(RowSelection.move(.down, from: "C", in: rows) == "C")
        #expect(RowSelection.move(.up, from: "A", in: ["A"]) == "A")
        #expect(RowSelection.move(.down, from: "A", in: ["A"]) == "A")
    }

    @Test("With nothing selected, ↓ selects the first row and ↑ the last")
    func startsFromNothing() {
        let rows = ["A", "B", "C"]
        #expect(RowSelection.move(.down, from: nil, in: rows) == "A")
        #expect(RowSelection.move(.up, from: nil, in: rows) == "C")
    }

    @Test("A selection the rows no longer list counts as nothing selected")
    func startsFromAnUnlistedRow() {
        let rows = ["A", "B", "C"]
        #expect(RowSelection.move(.down, from: "gone", in: rows) == "A")
        #expect(RowSelection.move(.up, from: "gone", in: rows) == "C")
    }

    @Test("Without rows there is nothing to select")
    func noRows() {
        #expect(RowSelection.move(.down, from: nil, in: [String]()) == nil)
        #expect(RowSelection.move(.up, from: "A", in: [String]()) == nil)
    }

    // MARK: When the rows change

    @Test("A row still listed stays selected, even where it moved")
    func keepsAListedRow() {
        #expect(RowSelection.keep("B", from: ["A", "B", "C"], to: ["A", "B", "C"]) == "B")
        // A task added on the phone goes on top; another one left.
        #expect(RowSelection.keep("B", from: ["A", "B", "C"], to: ["N", "B", "C"]) == "B")
        #expect(RowSelection.keep("B", from: ["A", "B", "C"], to: ["C", "B"]) == "B")
    }

    @Test("A row that left gives the selection to the row that took its place")
    func nextRowTakesThePlace() {
        #expect(RowSelection.keep("A", from: ["A", "B", "C"], to: ["B", "C"]) == "B")
        #expect(RowSelection.keep("B", from: ["A", "B", "C"], to: ["A", "C"]) == "C")
        // The row after it left too: the next one still there.
        #expect(RowSelection.keep("A", from: ["A", "B", "C"], to: ["C"]) == "C")
    }

    @Test("The last row that left gives the selection to the nearest one above")
    func previousRowWhenNoneFollows() {
        #expect(RowSelection.keep("C", from: ["A", "B", "C"], to: ["A", "B"]) == "B")
        #expect(RowSelection.keep("C", from: ["A", "B", "C"], to: ["A"]) == "A")
    }

    @Test("When every row is new, the first one is selected")
    func everyRowReplaced() {
        // A new day at midnight, with the panel open.
        #expect(RowSelection.keep("A", from: ["A", "B"], to: ["X", "Y"]) == "X")
        // A selection that was not even listed before.
        #expect(RowSelection.keep("gone", from: ["A", "B"], to: ["A", "B"]) == "A")
    }

    @Test("No row left, or nothing selected, gives nothing")
    func nothingToKeep() {
        #expect(RowSelection.keep("A", from: ["A", "B"], to: [String]()) == nil)
        #expect(RowSelection.keep(nil, from: ["A", "B"], to: ["A", "B"]) == nil)
    }

    // MARK: The panel's rows

    /// The rows of the panel (`PanelRow` in the app): a task has a row of
    /// its own among the open tasks and another among the completed ones.
    private enum Row: Hashable {
        case open(String)
        case completedTitle
        case completed(String)
    }

    @Test("A ticked task leaves the selection in place instead of taking it to Completed")
    func tickedTaskLeavesTheSelection() {
        // Completed section expanded: after its 1.5 s, A moves down there.
        let before: [Row] = [.open("A"), .open("B"), .completedTitle, .completed("X")]
        let after: [Row] = [.open("B"), .completedTitle, .completed("A"), .completed("X")]
        #expect(RowSelection.keep(.open("A"), from: before, to: after) == .open("B"))
    }

    @Test("The last open task ticked gives the selection to the Completed title")
    func lastOpenTaskTicked() {
        // Section collapsed: the completed tasks have no rows.
        let before: [Row] = [.open("A"), .completedTitle]
        let after: [Row] = [.completedTitle]
        #expect(RowSelection.keep(.open("A"), from: before, to: after) == .completedTitle)
    }

    @Test("An unticked task leaves the selection among the completed ones")
    func untickedTaskLeavesTheSelection() {
        let before: [Row] = [.open("A"), .completedTitle, .completed("X"), .completed("Y")]
        let after: [Row] = [.open("X"), .open("A"), .completedTitle, .completed("Y")]
        #expect(RowSelection.keep(.completed("X"), from: before, to: after) == .completed("Y"))
        // The only completed one: the section goes with it, so the nearest
        // row above that is still there, an open task.
        let lastBefore: [Row] = [.open("A"), .completedTitle, .completed("X")]
        let lastAfter: [Row] = [.open("X"), .open("A")]
        #expect(RowSelection.keep(.completed("X"), from: lastBefore, to: lastAfter) == .open("A"))
    }
}
