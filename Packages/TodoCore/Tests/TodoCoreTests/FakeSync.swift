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
/// was asked. Its snapshots hold no task; each is told apart by its
/// `fetchedAt` (`snapshot(day:call:index:)`).
final class FakeTodayProvider: TodayProvider {
    struct Call: Equatable, Sendable {
        let day: LocalDay
        let panelOpened: Bool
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

    /// The answers to the calls to come, after those already scripted.
    func script(_ answers: Answer...) {
        state.withLock { $0.script += answers }
    }

    func setFallback(_ answer: Answer) {
        state.withLock { $0.fallback = answer }
    }

    /// The snapshot number `index` of call number `call` (from 1).
    static func snapshot(day: LocalDay, call: Int, index: Int = 0) -> TodaySnapshot {
        TodaySnapshot(
            day: day,
            tasks: [],
            lists: [],
            source: .myDay,
            fetchedAt: Date(timeIntervalSinceReferenceDate: Double(call * 10 + index))
        )
    }

    func snapshots(for day: LocalDay, panelOpened: Bool) -> AsyncThrowingStream<TodaySnapshot, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: TodaySnapshot.self)
        continuation.onTermination = { [weak self] termination in
            if case .cancelled = termination {
                self?.state.withLock { $0.cancelled += 1 }
            }
        }
        let (call, answer) = state.withLock { (state: inout State) -> (Int, Answer) in
            state.calls.append(Call(day: day, panelOpened: panelOpened))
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
                continuation.yield(Self.snapshot(day: day, call: call, index: index))
            }
            continuation.finish()
        case .fail(let error):
            continuation.finish(throwing: error)
        case .oneThenHold:
            continuation.yield(Self.snapshot(day: day, call: call))
        case .hold:
            break
        }
        return stream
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
                held.continuation.yield(Self.snapshot(day: held.day, call: held.call, index: index))
            }
            held.continuation.finish()
        case .fail(let error):
            held.continuation.finish(throwing: error)
        case .hold, .oneThenHold:
            Issue.record("A release answers")
        }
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
