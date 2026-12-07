import Foundation
import Synchronization
import Testing
@testable import TodoCore

/// A clock that moves only when the test says so, and the date that goes
/// with it: the engine's timers wait on it, and its `now` reads `date`.
///
/// A wait whose deadline has passed when it starts returns at once, so a
/// test may move the clock before the task that waits has started.
final class ManualClock: Clock {
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        let id: Int
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var sleepers: [Sleeper] = []
        /// Waits cancelled before they were registered.
        var cancelled: Set<Int> = []
        var lastID = 0
    }

    private let state = Mutex(State())
    /// The date at `Instant(offset: .zero)`.
    let startDate: Date

    init(startDate: Date) {
        self.startDate = startDate
    }

    var now: Instant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    /// The date on the same time line: `startDate` plus the time moved.
    var date: Date {
        startDate.addingTimeInterval(now.offset / .seconds(1))
    }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = state.withLock { (state: inout State) in
            state.lastID += 1
            return state.lastID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let answer: Result<Void, any Error>? = state.withLock { (state: inout State) in
                    if state.cancelled.remove(id) != nil { return .failure(CancellationError()) }
                    if deadline <= state.now { return .success(()) }
                    state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    return nil
                }
                if let answer {
                    continuation.resume(with: answer)
                }
            }
        } onCancel: {
            let sleeper = state.withLock { (state: inout State) -> Sleeper? in
                if let index = state.sleepers.firstIndex(where: { $0.id == id }) {
                    return state.sleepers.remove(at: index)
                }
                state.cancelled.insert(id)
                return nil
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock forward, and ends every wait whose deadline it passes.
    func advance(by duration: Duration) {
        let due = state.withLock { (state: inout State) -> [Sleeper] in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            let due = state.sleepers.filter { $0.deadline <= now }
            state.sleepers.removeAll { $0.deadline <= now }
            return due
        }
        for sleeper in due {
            sleeper.continuation.resume()
        }
    }
}

/// A `TodayProvider` that answers what the test says, and records what it
/// was asked. Its snapshots hold the tasks the test sets (none at first);
/// each is told apart by its `fetchedAt` (`snapshot(day:call:index:)`).
final class FakeTodayProvider: TodayProvider {
    struct Call: Equatable, Sendable {
        let day: LocalDay
        let urgency: ReadUrgency
    }

    enum Answer: Sendable {
        /// This many snapshots of the day asked for, then the end.
        case snapshots(Int)
        /// No snapshot: this error.
        case fail(any Error)
        /// Nothing until `release(with:)`.
        case hold
        /// One snapshot, then nothing until `release(with:)`: the feed has
        /// answered, the sweep runs.
        case oneThenHold
    }

    private struct Held {
        let call: Int
        let day: LocalDay
        var nextIndex: Int
        let continuation: AsyncThrowingStream<TodaySnapshot, any Error>.Continuation
    }

    private struct State {
        var calls: [Call] = []
        /// The answers to the next calls, in order; then `fallback`.
        var script: [Answer] = []
        var fallback: Answer
        var held: [Held] = []
        var cancelled = 0
        /// The tasks of every snapshot from now on.
        var tasks: [TodoTask] = []
        /// What `apply(_:toTask:)` was told, in order.
        var updates: [Update] = []
    }

    struct Update: Equatable, Sendable {
        let update: TaskUpdate
        let taskID: String
    }

    private let state: Mutex<State>

    init(_ script: [Answer] = [], fallback: Answer = .snapshots(1)) {
        state = Mutex(State(script: script, fallback: fallback))
    }

    var calls: [Call] {
        state.withLock { $0.calls }
    }

    /// Streams waiting for `release(with:)`.
    var heldCount: Int {
        state.withLock { $0.held.count }
    }

    /// Streams the reader stopped listening to before their end.
    var cancelledCount: Int {
        state.withLock { $0.cancelled }
    }

    /// What the engine handed over with `apply(_:toTask:)`.
    var updates: [Update] {
        state.withLock { $0.updates }
    }

    /// The tasks of the snapshots from now on, held ones included.
    func setTasks(_ tasks: [TodoTask]) {
        state.withLock { $0.tasks = tasks }
    }

    func apply(_ update: TaskUpdate, toTask taskID: String) async {
        state.withLock { $0.updates.append(Update(update: update, taskID: taskID)) }
    }

    /// The answers to the calls to come, after those already scripted.
    func script(_ answers: Answer...) {
        state.withLock { $0.script += answers }
    }

    func setFallback(_ answer: Answer) {
        state.withLock { $0.fallback = answer }
    }

    /// The snapshot number `index` of call number `call` (from 1).
    static func snapshot(day: LocalDay, call: Int, index: Int = 0, tasks: [TodoTask] = []) -> TodaySnapshot {
        TodaySnapshot(
            day: day,
            tasks: tasks,
            lists: [],
            source: .myDay,
            fetchedAt: Date(timeIntervalSinceReferenceDate: Double(call * 10 + index))
        )
    }

    func snapshots(for day: LocalDay, urgency: ReadUrgency) -> AsyncThrowingStream<TodaySnapshot, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: TodaySnapshot.self)
        continuation.onTermination = { [weak self] termination in
            if case .cancelled = termination {
                self?.state.withLock { $0.cancelled += 1 }
            }
        }
        let (call, answer) = state.withLock { (state: inout State) -> (Int, Answer) in
            state.calls.append(Call(day: day, urgency: urgency))
            let answer = state.script.isEmpty ? state.fallback : state.script.removeFirst()
            let call = state.calls.count
            switch answer {
            case .hold:
                state.held.append(Held(call: call, day: day, nextIndex: 0, continuation: continuation))
            case .oneThenHold:
                state.held.append(Held(call: call, day: day, nextIndex: 1, continuation: continuation))
            case .snapshots, .fail:
                break
            }
            return (call, answer)
        }
        switch answer {
        case .snapshots(let count):
            for index in 0..<count {
                continuation.yield(snapshot(day: day, call: call, index: index))
            }
            continuation.finish()
        case .fail(let error):
            continuation.finish(throwing: error)
        case .oneThenHold:
            continuation.yield(snapshot(day: day, call: call))
        case .hold:
            break
        }
        return stream
    }

    /// `Self.snapshot(day:call:index:)` with the tasks set now.
    private func snapshot(day: LocalDay, call: Int, index: Int = 0) -> TodaySnapshot {
        Self.snapshot(day: day, call: call, index: index, tasks: state.withLock { $0.tasks })
    }

    /// Answers the oldest stream held: `.snapshots(n)` yields the next `n`
    /// snapshots of its call, then ends it.
    func release(with answer: Answer) {
        guard let held = state.withLock({ (state: inout State) -> Held? in
            state.held.isEmpty ? nil : state.held.removeFirst()
        }) else {
            Issue.record("No stream is held")
            return
        }
        switch answer {
        case .snapshots(let count):
            for index in held.nextIndex..<(held.nextIndex + count) {
                held.continuation.yield(snapshot(day: held.day, call: held.call, index: index))
            }
            held.continuation.finish()
        case .fail(let error):
            held.continuation.finish(throwing: error)
        case .hold, .oneThenHold:
            Issue.record("A release answers")
        }
    }
}

/// A `TaskWriter` that answers what the test says, and records each call:
/// the ticks in `writes`, the creates in `creates`, the searches for a
/// created task in `lookups`, the due dates in `dueDays`. One script answers
/// all four, in the order they come.
///
/// It stands for Graph too: the tasks its creates made (`.ok`, or
/// `.appliedThenFail`) are on the "server", where `findTask` finds them by
/// title. The fake knows no dates: the engine's `since` is only recorded.
/// One writer can serve two engines in turn, as Graph serves the app
/// before and after a quit.
final class FakeTaskWriter: TaskWriter {
    struct Write: Hashable, Sendable {
        let isCompleted: Bool
        let taskID: String
    }

    /// One call to `findTask(title:createdSince:inList:)`.
    struct Lookup: Hashable, Sendable {
        let title: String
        let since: Date
        /// The list asked for: `nil` for the default list.
        var listID: String? = nil
    }

    /// One call to `setDueDay(_:taskID:listID:)`.
    struct DueDay: Hashable, Sendable {
        let day: LocalDay
        let taskID: String
        let listID: String
    }

    enum Answer: Sendable {
        /// Done.
        case ok
        /// This error.
        case fail(any Error)
        /// The server does the work, then the app gets this error instead
        /// of the answer: a timeout after the request was sent.
        case appliedThenFail(any Error)
        /// Nothing until `release(with:)`, then the answer given there.
        case hold
    }

    private struct State {
        var writes: [Write] = []
        /// The titles of the creates asked for, in order.
        var creates: [String] = []
        /// The list each create asked for, in the same order: `nil` for the
        /// default list.
        var createLists: [String?] = []
        var lookups: [Lookup] = []
        var dueDays: [DueDay] = []
        /// The tasks the creates made, with their titles.
        var server: [(title: String, address: TaskAddress)] = []
        /// The answers to the next calls, in order; then `ok`.
        var script: [Answer] = []
        var held: [CheckedContinuation<Answer, Never>] = []
    }

    /// The list a created task goes to unless another is asked for: the
    /// default list of the samples.
    static let defaultListID = "fake-id-0001"

    /// Where the `number`-th create (from 1) puts its task, asked for the
    /// list `listID`. Every list asked for exists here.
    static func created(_ number: Int, in listID: String? = nil) -> TaskAddress {
        TaskAddress(taskID: "server-\(number)", listID: listID ?? defaultListID)
    }

    private let state: Mutex<State>

    init(_ script: [Answer] = []) {
        state = Mutex(State(script: script))
    }

    /// Every write asked for, in order, held ones included.
    var writes: [Write] {
        state.withLock { $0.writes }
    }

    /// The titles of every create asked for, in order, held ones included.
    var creates: [String] {
        state.withLock { $0.creates }
    }

    /// The list every create asked for, in order: `nil` for the default list.
    var createLists: [String?] {
        state.withLock { $0.createLists }
    }

    /// Every search for a created task, in order.
    var lookups: [Lookup] {
        state.withLock { $0.lookups }
    }

    /// Every due date asked for, in order, held ones included.
    var dueDays: [DueDay] {
        state.withLock { $0.dueDays }
    }

    /// The tasks the creates made, by address, in order.
    var serverTasks: [TaskAddress] {
        state.withLock { $0.server.map(\.address) }
    }

    /// Writes waiting for `release(with:)`.
    var heldCount: Int {
        state.withLock { $0.held.count }
    }

    /// The answers to the writes to come, after those already scripted.
    func script(_ answers: Answer...) {
        state.withLock { $0.script += answers }
    }

    func setCompleted(_ isCompleted: Bool, taskID: String, listID: String) async throws {
        let answer = state.withLock { (state: inout State) -> Answer in
            state.writes.append(Write(isCompleted: isCompleted, taskID: taskID))
            return state.script.isEmpty ? .ok : state.script.removeFirst()
        }
        try await respond(with: answer)
    }

    func setDueDay(_ day: LocalDay, taskID: String, listID: String) async throws {
        let answer = state.withLock { (state: inout State) -> Answer in
            state.dueDays.append(DueDay(day: day, taskID: taskID, listID: listID))
            return state.script.isEmpty ? .ok : state.script.removeFirst()
        }
        try await respond(with: answer)
    }

    func createTask(title: String, inList listID: String?) async throws -> TaskAddress {
        let (number, answer) = state.withLock { (state: inout State) -> (Int, Answer) in
            state.creates.append(title)
            state.createLists.append(listID)
            return (state.creates.count, state.script.isEmpty ? .ok : state.script.removeFirst())
        }
        let address = Self.created(number, in: listID)
        try await respond(with: answer) {
            self.state.withLock { $0.server.append((title, address)) }
        }
        return address
    }

    func findTask(title: String, createdSince since: Date, inList listID: String?) async throws -> TaskAddress? {
        let answer = state.withLock { (state: inout State) -> Answer in
            state.lookups.append(Lookup(title: title, since: since, listID: listID))
            return state.script.isEmpty ? .ok : state.script.removeFirst()
        }
        try await respond(with: answer)
        let list = listID ?? Self.defaultListID
        return state.withLock { state in
            state.server.first { $0.title == title && $0.address.listID == list }?.address
        }
    }

    /// Answers a call: `applied` is what the server does when the work is
    /// carried out, whether the app hears of it or not.
    private func respond(with answer: Answer, applied: () -> Void = {}) async throws {
        switch answer {
        case .ok:
            applied()
        case .fail(let error):
            throw error
        case .appliedThenFail(let error):
            applied()
            throw error
        case .hold:
            let released = await withCheckedContinuation { (continuation: CheckedContinuation<Answer, Never>) in
                state.withLock { $0.held.append(continuation) }
            }
            try await respond(with: released, applied: applied)
        }
    }

    /// Answers the oldest call held.
    func release(with answer: Answer) {
        guard let held = state.withLock({ (state: inout State) -> CheckedContinuation<Answer, Never>? in
            state.held.isEmpty ? nil : state.held.removeFirst()
        }) else {
            Issue.record("No write is held")
            return
        }
        if case .hold = answer {
            Issue.record("A release answers")
        }
        held.resume(returning: answer)
    }
}

/// Stands for `AccountStore.isSignedIn`, which the engine asks before it
/// shows a snapshot.
@MainActor
final class SignedInFlag {
    var value = true
}

/// Waits until `condition` holds, giving way to the other tasks meanwhile;
/// `false` if it still does not after five seconds. Nothing sleeps: the
/// loop only yields.
@MainActor
func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        await Task.yield()
    }
    return await condition()
}

/// Gives way to the other tasks for a while, so that what should not happen
/// has had its chance to.
func giveWay() async {
    for _ in 0..<200 {
        await Task.yield()
    }
}
