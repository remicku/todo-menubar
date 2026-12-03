import Foundation
import Testing
@testable import TodoCore

/// `@MainActor`, like `TodayStore`, which the tests read.
@MainActor
@Suite("Sync engine")
struct SyncEngineTests {
    /// The engine, wired to a fake provider, a real `TodayStore` in a
    /// temporary folder, and a clock that moves only when the test says so.
    @MainActor
    struct Harness {
        /// 08:00 UTC, 09:00 in Paris, on November 15, 2026.
        static let start = Date(timeIntervalSince1970: 1_794_729_600)
        /// The force unwraps are on valid dates.
        static let today = LocalDay(year: 2026, month: 11, day: 15)!
        static let tomorrow = LocalDay(year: 2026, month: 11, day: 16)!
        static let paris: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
            return calendar
        }()

        let clock = ManualClock(startDate: start)
        let provider: FakeTodayProvider
        let folder = TemporaryDirectory()
        let signedIn = SignedInFlag()
        let store: TodayStore
        let engine: SyncEngine

        init(_ script: [FakeTodayProvider.Answer] = [], fallback: FakeTodayProvider.Answer = .snapshots(1)) {
            provider = FakeTodayProvider(script, fallback: fallback)
            store = TodayStore(cache: SnapshotStore(directory: folder.url), today: Self.today)
            let clock = clock
            let signedIn = signedIn
            engine = SyncEngine(
                provider: provider,
                store: store,
                isSignedIn: { signedIn.value },
                clock: clock,
                now: { clock.date },
                calendar: Self.paris
            )
        }

        /// The date `seconds` after the start.
        func at(_ seconds: Double) -> Date {
            Self.start.addingTimeInterval(seconds)
        }

        /// Starts the engine and waits for its first refresh to end.
        func started() async {
            await engine.start()
            await engine.settled()
        }

        /// Moves the clock forward, then waits for the refresh this makes
        /// (the `calls`-th call to the provider) to end. Not for a refresh
        /// the provider holds: it would never end.
        func advance(_ seconds: Double, untilCall calls: Int) async {
            clock.advance(by: .seconds(seconds))
            #expect(await eventually { provider.calls.count == calls }, "call \(calls) after \(seconds) s")
            await engine.settled()
        }

        /// Moves the clock forward, and checks that no refresh comes of it.
        func advanceQuietly(_ seconds: Double) async {
            let calls = provider.calls.count
            clock.advance(by: .seconds(seconds))
            await giveWay()
            #expect(provider.calls.count == calls, "no call after \(seconds) s")
        }

        /// Waits until `count` calls of `refresh(reason:)` wait for a refresh.
        func waitForWaiters(_ count: Int) async {
            #expect(await eventually { await engine.waiters == count })
        }
    }

    // MARK: Start and stop

    @Test("Start refreshes at once, shows the snapshot and says synced")
    func start() async {
        let harness = Harness()

        await harness.started()

        #expect(harness.provider.calls == [.init(day: Harness.today, panelOpened: false)])
        #expect(harness.store.snapshot == FakeTodayProvider.snapshot(day: Harness.today, call: 1))
        #expect(harness.store.status == .synced(at: Harness.start))
        // Saved for the next launch, by the store.
        #expect(SnapshotStore(directory: harness.folder.url).load() != nil)
    }

    @Test("Each snapshot is shown; the first one ends Syncing, the rest comes later")
    func twoSnapshots() async {
        let harness = Harness([.oneThenHold])

        await harness.engine.start()

        #expect(await eventually { harness.store.snapshot == FakeTodayProvider.snapshot(day: Harness.today, call: 1) })
        #expect(await eventually { harness.store.status == .synced(at: Harness.start) })
        harness.provider.release(with: .snapshots(1))
        await harness.engine.settled()
        #expect(harness.store.snapshot == FakeTodayProvider.snapshot(day: Harness.today, call: 1, index: 1))
    }

    @Test("Stop cancels the refresh under way, shows nothing it brings, and polls no more")
    func stop() async {
        let harness = Harness([.hold])
        await harness.engine.start()
        #expect(await eventually { harness.provider.heldCount == 1 })
        #expect(harness.store.status == .syncing)

        await harness.engine.stop()

        #expect(harness.store.status == .idle)
        #expect(await eventually { harness.provider.cancelledCount == 1 })
        harness.provider.release(with: .snapshots(1))
        await giveWay()
        #expect(harness.store.snapshot == nil)
        await harness.advanceQuietly(15 * 60)
        await harness.engine.refresh(reason: .panelOpened)
        #expect(harness.provider.calls.count == 1)

        // A new session starts afresh.
        await harness.started()
        #expect(harness.provider.calls.count == 2)
        #expect(harness.store.snapshot == FakeTodayProvider.snapshot(day: Harness.today, call: 2))
    }

    @Test("A snapshot that comes back while the account signs out is neither shown nor saved")
    func signingOut() async {
        let harness = Harness([.hold])
        await harness.engine.start()
        #expect(await eventually { harness.provider.heldCount == 1 })

        // `AccountStore.signOut()` changes its state first, on the main actor.
        harness.signedIn.value = false
        harness.provider.release(with: .snapshots(1))
        await harness.engine.settled()

        #expect(harness.store.snapshot == nil)
        #expect(harness.folder.fileNames.isEmpty)
    }

    // MARK: One refresh at a time

    @Test("Two overlapping refreshes make one provider call")
    func overlapping() async {
        let harness = Harness([.hold])
        await harness.engine.start()
        #expect(await eventually { harness.provider.heldCount == 1 })

        let wake = Task { await harness.engine.refresh(reason: .wake) }
        let again = Task { await harness.engine.refresh(reason: .wake) }
        await harness.waitForWaiters(2)
        harness.provider.release(with: .snapshots(1))
        await wake.value
        await again.value

        #expect(harness.provider.calls.count == 1)
    }

    @Test("A write, a new day or the panel opening during a refresh get one more refresh after it, together")
    func followUp() async {
        let harness = Harness([.hold])
        await harness.engine.start()
        #expect(await eventually { harness.provider.heldCount == 1 })

        let requests = [SyncEngine.Reason.write, .dayChanged, .panelOpened, .wake].map { reason in
            Task { await harness.engine.refresh(reason: reason) }
        }
        await harness.waitForWaiters(4)
        harness.provider.release(with: .snapshots(1))
        for request in requests {
            await request.value
        }

        // The second one knows the panel is open: it may sweep sooner (§4.4).
        #expect(harness.provider.calls == [
            .init(day: Harness.today, panelOpened: false),
            .init(day: Harness.today, panelOpened: true),
        ])
    }

    @Test("The panel opening during a refresh for the panel joins it")
    func panelJoinsPanel() async {
        let harness = Harness([.snapshots(1), .hold])
        await harness.started()
        let opening = Task { await harness.engine.setPanelVisible(true) }
        #expect(await eventually { harness.provider.heldCount == 1 })
        // Closed and opened again before the answer.
        await harness.engine.setPanelVisible(false)
        let again = Task { await harness.engine.setPanelVisible(true) }
        await harness.waitForWaiters(2)
        harness.provider.release(with: .snapshots(1))
        await opening.value
        await again.value

        #expect(harness.provider.calls.count == 2)
    }

    // MARK: Timer

    @Test("Every 60 s while the panel is closed, every 15 s while it is open")
    func pollIntervals() async {
        let harness = Harness()
        await harness.started()

        await harness.advanceQuietly(59)
        await harness.advance(1, untilCall: 2)

        // Opening refreshes at once, for the panel.
        await harness.engine.setPanelVisible(true)
        #expect(harness.provider.calls.count == 3)
        #expect(harness.provider.calls.last?.panelOpened == true)
        await harness.advanceQuietly(14)
        await harness.advance(1, untilCall: 4)
        #expect(harness.provider.calls.last?.panelOpened == false)

        // Closed: the timer set while it was open runs out, then 60 s.
        await harness.engine.setPanelVisible(false)
        await harness.advance(15, untilCall: 5)
        await harness.advanceQuietly(59)
        await harness.advance(1, untilCall: 6)
    }

    @Test("A write refreshes 1.5 s later, once for writes close together")
    func afterWrite() async {
        let harness = Harness()
        await harness.started()

        await harness.engine.writeSucceeded()
        await harness.advanceQuietly(1)
        await harness.engine.writeSucceeded()
        await harness.advanceQuietly(1)
        await harness.advance(0.5, untilCall: 2)
        await harness.advanceQuietly(10)
    }

    // MARK: Failures

    @Test("Backoff: 2 s, 5 s, 15 s, 60 s, then every 5 minutes, until a success")
    func backoff() async {
        let harness = Harness(fallback: .fail(URLError(.timedOut)))
        await harness.started()
        #expect(harness.store.status == .failing(nextTry: harness.at(2)))

        var elapsed = 0.0
        for (call, wait) in [2.0, 5, 15, 60, 300, 300].enumerated() {
            await harness.advanceQuietly(wait - 0.5)
            await harness.advance(0.5, untilCall: call + 2)
            elapsed += wait
            let next = call + 1 < 6 ? [2.0, 5, 15, 60, 300, 300, 300][call + 1] : 300
            #expect(harness.store.status == .failing(nextTry: harness.at(elapsed + next)))
        }

        // A success resets it.
        harness.provider.setFallback(.snapshots(1))
        await harness.advance(300, untilCall: 8)
        #expect(harness.store.status == .synced(at: harness.at(elapsed + 300)))
        harness.provider.setFallback(.fail(URLError(.timedOut)))
        await harness.advance(60, untilCall: 9)
        #expect(harness.store.status == .failing(nextTry: harness.at(elapsed + 362)))
    }

    @Test("The server's Retry-After wins over the backoff, and holds the other events")
    func retryAfter() async {
        let throttled = APIError.status(429, retryAfter: .seconds(30), code: "activityLimitReached")
        let harness = Harness([.fail(throttled)])
        await harness.started()
        #expect(harness.store.status == .failing(nextTry: harness.at(30)))

        await harness.engine.refresh(reason: .panelOpened)
        await harness.engine.refresh(reason: .wake)
        #expect(harness.provider.calls.count == 1)
        await harness.advanceQuietly(29)
        await harness.advance(1, untilCall: 2)

        #expect(harness.store.status == .synced(at: harness.at(30)))
        await harness.engine.refresh(reason: .wake)
        #expect(harness.provider.calls.count == 3)
    }

    @Test("After a refusal only a sign-in fixes, the timer stops; events try again")
    func signInRequired() async {
        let harness = Harness(fallback: .fail(OAuthError.reauthenticationRequired))
        await harness.started()
        #expect(harness.store.status == .signInRequired)

        await harness.advanceQuietly(15 * 60)
        #expect(harness.store.status == .signInRequired)

        harness.provider.setFallback(.snapshots(1))
        await harness.engine.refresh(reason: .panelOpened)
        #expect(harness.provider.calls.count == 2)
        #expect(harness.store.status == .synced(at: harness.at(15 * 60)))
    }

    @Test("A refresh dropped for another reason than a sign-out does not stop the timer")
    func cancelledKeepsPolling() async {
        // The token provider throws this when a sign-out overtakes a refresh;
        // it may also come from a cancelled request.
        let harness = Harness([.snapshots(1), .fail(CancellationError())])
        await harness.started()

        await harness.advance(60, untilCall: 2)
        #expect(harness.store.status == .synced(at: Harness.start))
        await harness.advance(60, untilCall: 3)
    }

    // MARK: Status

    @Test("Status: synced, syncing, synced again")
    func statusSyncing() async {
        let harness = Harness([.snapshots(1), .hold])
        await harness.started()
        #expect(harness.store.status == .synced(at: Harness.start))

        harness.clock.advance(by: .seconds(60))
        #expect(await eventually { harness.store.status == .syncing })
        // The status changes just before the provider is asked: release
        // only what it holds.
        #expect(await eventually { harness.provider.heldCount == 1 })
        harness.provider.release(with: .snapshots(1))
        await harness.engine.settled()

        #expect(harness.store.status == .synced(at: harness.at(60)))
    }

    @Test("Status: a failure is an error, or offline when the Mac has no connection", arguments: [
        (URLError(.timedOut) as any Error, false),
        (APIError.status(503), false),
        (APIError.status(400, code: "invalidRequest"), false),
        (APIError.invalidResponse, false),
        (URLError(.notConnectedToInternet), true),
        (URLError(.networkConnectionLost), true),
    ])
    func statusFailure(error: any Error, offline: Bool) async {
        let harness = Harness([.snapshots(1), .fail(error)])
        await harness.started()

        await harness.advance(60, untilCall: 2)

        #expect(harness.store.status == (offline ? .offline : .failing(nextTry: harness.at(62))))
    }

    @Test("Status: offline when the Mac says so; back online, a refresh at once")
    func network() async {
        let harness = Harness()
        await harness.started()

        await harness.engine.networkChanged(isOnline: false)
        #expect(harness.store.status == .offline)
        await harness.engine.networkChanged(isOnline: false)
        #expect(harness.provider.calls.count == 1)

        harness.clock.advance(by: .seconds(30))
        await harness.engine.networkChanged(isOnline: true)
        await harness.engine.settled()
        #expect(harness.provider.calls.count == 2)
        #expect(harness.store.status == .synced(at: harness.at(30)))
    }

    @Test("Watchdog: ten minutes with no success turn a refresh that never ends orange")
    func watchdogStuck() async {
        let harness = Harness([.snapshots(1), .hold])
        await harness.started()
        harness.clock.advance(by: .seconds(60))
        #expect(await eventually { harness.provider.heldCount == 1 })
        #expect(await eventually { harness.store.status == .syncing })

        harness.clock.advance(by: .seconds(539))
        await giveWay()
        #expect(harness.store.status == .syncing)
        harness.clock.advance(by: .seconds(1))

        #expect(await eventually { harness.store.status == .stalled(lastSuccess: Harness.start) })
        // Orange until a refresh works.
        harness.provider.release(with: .snapshots(1))
        await harness.engine.settled()
        #expect(harness.store.status == .synced(at: harness.at(600)))
    }

    @Test("Watchdog: ten minutes of \"no connection\" on a Mac that is online turn orange")
    func watchdogOffline() async {
        let harness = Harness(fallback: .fail(URLError(.notConnectedToInternet)))
        await harness.started()
        #expect(harness.store.status == .offline)

        harness.clock.advance(by: .seconds(600))

        #expect(await eventually { harness.store.status == .stalled(lastSuccess: nil) })
    }

    @Test("Watchdog: a failure stays an error, which says when the next try comes")
    func watchdogFailing() async {
        let harness = Harness(fallback: .fail(URLError(.timedOut)))
        await harness.started()

        harness.clock.advance(by: .seconds(600))
        #expect(await eventually { await harness.engine.watchdogTripped })
        #expect(await eventually { harness.provider.calls.count == 2 })
        await harness.engine.settled()

        // The timer of the first failure fired at 600 s too: the second
        // failure waits 5 s.
        #expect(harness.store.status == .failing(nextTry: harness.at(605)))
    }

    @Test("Watchdog: not while the Mac says it is offline")
    func watchdogNotOffline() async {
        let harness = Harness(fallback: .fail(URLError(.notConnectedToInternet)))
        await harness.started()
        await harness.engine.networkChanged(isOnline: false)

        harness.clock.advance(by: .seconds(600))
        await giveWay()

        #expect(harness.store.status == .offline)
    }

    // MARK: Day

    @Test("A day change greys the snapshot at once and forces a refresh of the new day")
    func dayChange() async {
        let harness = Harness([.snapshots(1), .hold])
        await harness.started()
        harness.clock.advance(by: .seconds(60))
        #expect(await eventually { harness.provider.heldCount == 1 })
        // The refresh of the 15th has not answered at midnight in Paris.
        harness.clock.advance(by: .seconds(15 * 60 * 60 - 60 + 30))

        let dayChange = Task { await harness.engine.refresh(reason: .dayChanged) }
        #expect(await eventually { harness.store.today == Harness.tomorrow })
        #expect(harness.store.isStale)
        await harness.waitForWaiters(1)
        harness.provider.release(with: .snapshots(1))
        await dayChange.value

        #expect(harness.provider.calls.last == .init(day: Harness.tomorrow, panelOpened: false))
        #expect(harness.store.snapshot?.day == Harness.tomorrow)
        #expect(!harness.store.isStale)
    }

    @Test("A refresh after midnight reads the new day, even if no day change was heard")
    func dayFromClock() async {
        let harness = Harness()
        await harness.started()

        await harness.advance(15 * 60 * 60 + 30, untilCall: 2)

        #expect(harness.provider.calls.last?.day == Harness.tomorrow)
        #expect(harness.store.today == Harness.tomorrow)
        #expect(!harness.store.isStale)
    }
}
