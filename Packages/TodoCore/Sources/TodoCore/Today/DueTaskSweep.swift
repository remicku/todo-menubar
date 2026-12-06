import Foundation

/// Asks Graph for the tasks due in a window, one request per list, two
/// lists at a time (PLAN.md decision 29, §4.4).
///
/// The My Day feed leaves out the tasks that are only due today (S10), and
/// Graph has no query across lists (G4), so the app asks each list. Two at a
/// time halves the time of one at a time (G15), and stays within the
/// mailbox's limit of four requests at once (G9) even when a feed refresh and
/// a write are out at the same moment: the one exception to "requests are
/// serial" (`CLAUDE.md`). The official fallback (step 6.2) runs the same
/// sweep with a window open towards the past.
struct DueTaskSweep: Sendable {
    /// How many requests the sweep has out at once.
    static let concurrentRequests = 2

    private let graph: GraphAPI

    init(graph: GraphAPI) {
        self.graph = graph
    }

    /// The `dueDateTime` values Graph writes for the tasks due on `day`:
    /// from `day − 1` at 12:00 UTC to `day` at 11:59:59 UTC.
    ///
    /// Graph writes a due date as local midnight converted to UTC (G12), and
    /// the app reads it back as the UTC day of that instant plus 12 hours
    /// (decision 31). This window holds exactly the instants that rule reads
    /// as `day`, whatever zone the date was set in, from UTC−11 to UTC+12.
    static func window(dueOn day: LocalDay) -> (from: Date, to: Date) {
        let from = day.advanced(by: -1).noon(in: .gmt)
        let to = day.noon(in: .gmt).addingTimeInterval(-1)
        return (from, to)
    }

    /// The tasks of `lists` whose due date falls in the window, list after
    /// list in the order of `lists`, each list's tasks in Graph's order.
    /// Open ones only, or completed ones too (`includingCompleted`): My Day
    /// keeps a task due today once it is ticked (S10), while the official
    /// source, whose window goes back years, wants the open ones.
    ///
    /// - Throws: the first error of any list. The requests still out are
    ///   cancelled and no other list is asked: the whole sweep failed, and
    ///   its caller keeps its last result (§4.4). A 429 on one list fails
    ///   the sweep like any other error (journal, step 3.2).
    func tasks(in lists: [TaskList], dueFrom: Date, dueTo: Date, includingCompleted: Bool) async throws -> [TodoTask] {
        let graph = graph
        return try await withThrowingTaskGroup(of: (index: Int, tasks: [TodoTask]).self) { group in
            // Answers come back in any order; each lands in its list's place.
            var tasksOfList = Array(repeating: [TodoTask](), count: lists.count)
            var nextIndex = 0

            // Starts the request for the next list not asked yet, if any.
            func askNextList() {
                guard nextIndex < lists.count else { return }
                let index = nextIndex
                let listID = lists[index].id
                group.addTask {
                    let tasks = includingCompleted
                        ? try await graph.tasks(listID: listID, dueFrom: dueFrom, dueTo: dueTo)
                        : try await graph.openTasks(listID: listID, dueFrom: dueFrom, dueTo: dueTo)
                    return (index, tasks)
                }
                nextIndex += 1
            }

            // Two requests out, then a new one each time one comes back.
            for _ in 0..<Self.concurrentRequests {
                askNextList()
            }
            // `next()` throws the first error. Leaving the group by throwing
            // cancels the requests still out and waits for them to end.
            while let answer = try await group.next() {
                tasksOfList[answer.index] = answer.tasks
                askNextList()
            }
            return tasksOfList.flatMap { $0 }
        }
    }
}
