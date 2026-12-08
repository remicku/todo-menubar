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
        /// My Day.
        let provider: FakeTodayProvider
        /// The tasks due today and overdue, from the official API.
        let official: FakeTodayProvider
        let writer: FakeTaskWriter
        let myDay = FakeMyDayService()
        let folder: TemporaryDirectory
        /// The settings, for the list a new task goes to: the default list
        /// unless a test chooses another.
        let defaults: TemporaryDefaults
        let preferences: Preferences
        let signedIn = SignedInFlag()
        let store: TodayStore
        let engine: SyncEngine

        /// - Parameter earlier: a harness whose app has quit: this one stands
        ///   for the next launch, with the files it left (`snapshot.json`,
        ///   `outbox.json`) and the same Graph (`writer`, whose script
        ///   `writes` then does not set). Its clock starts at `start` again.
        /// - Parameter source: the source chosen in the settings at launch.
        init(
            _ script: [FakeTodayProvider.Answer] = [],
            fallback: FakeTodayProvider.Answer = .snapshots(1),
            official officialScript: [FakeTodayProvider.Answer] = [],
            source: TodaySource = .myDay,
            writes: [FakeTaskWriter.Answer] = [],
            relaunching earlier: Harness? = nil
        ) {
            provider = FakeTodayProvider(script, fallback: fallback)
            official = FakeTodayProvider(officialScript)
            writer = earlier?.writer ?? FakeTaskWriter(writes)
            folder = earlier?.folder ?? TemporaryDirectory()
            defaults = earlier?.defaults ?? TemporaryDefaults()
            preferences = Preferences(defaults: defaults.defaults)
            let clock = clock
            store = TodayStore(
                cache: SnapshotStore(directory: folder.url),
                outbox: Outbox(directory: folder.url),
                today: Self.today,
                preferences: preferences,
                now: { clock.date }
            )
            let signedIn = signedIn
            engine = SyncEngine(
                provider: provider,
                official: official,
                source: source,
                writer: writer,
                myDay: myDay,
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

        /// Moves the clock forward, then waits for the refresh this makes to
        /// read the official source for the `calls`-th time, and to end.
        func advance(_ seconds: Double, untilOfficialCall calls: Int) async {
            clock.advance(by: .seconds(seconds))
            #expect(await eventually { official.calls.count == calls }, "official call \(calls) after \(seconds) s")
            await engine.settled()
        }

        /// Moves the clock forward, and checks that no refresh comes of it,
        /// from either source.
        func advanceQuietly(_ seconds: Double) async {
            let calls = (provider.calls.count, official.calls.count)
            clock.advance(by: .seconds(seconds))
            await giveWay()
            #expect(provider.calls.count == calls.0, "no call after \(seconds) s")
            #expect(official.calls.count == calls.1, "no official call after \(seconds) s")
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

        #expect(harness.provider.calls == [.init(day: Harness.today, urgency: .routine)])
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
            .init(day: Harness.today, urgency: .routine),
            .init(day: Harness.today, urgency: .now),
        ])
    }

    @Test("A refresh the person asks for during a refresh gets one more after it, which reads everything again")
    func requested() async {
        let harness = Harness([.hold])
        await harness.engine.start()
        #expect(await eventually { harness.provider.heldCount == 1 })

        let request = Task { await harness.engine.refresh(reason: .requested) }
        await harness.waitForWaiters(1)
        harness.provider.release(with: .snapshots(1))
        await request.value

        // A setting may have changed what to read, and the due-today sweep
        // runs even if the last one is recent (§4.4).
        #expect(harness.provider.calls == [
            .init(day: Harness.today, urgency: .routine),
            .init(day: Harness.today, urgency: .now),
        ])

        // On its own, it reads at once, as urgently.
        await harness.engine.refresh(reason: .requested)
        #expect(harness.provider.calls.count == 3)
        #expect(harness.provider.calls.last?.urgency == .now)
    }

    @Test("A refresh the person asks for during one they asked for still gets one more after it; the panel opening joins either")
    func requestedDuringRequested() async {
        let harness = Harness([.snapshots(1), .hold])
        await harness.started()
        let refresh = Task { await harness.engine.refresh(reason: .requested) }
        #expect(await eventually { harness.provider.heldCount == 1 })

        // "Include tasks due today" switched while Refresh reads, then the
        // panel opened: it needs no more than the refresh that follows.
        let request = Task { await harness.engine.refresh(reason: .requested) }
        let opening = Task { await harness.engine.setPanelVisible(true) }
        await harness.waitForWaiters(3)
        harness.provider.release(with: .snapshots(1))
        await refresh.value
        await request.value
        await opening.value

        #expect(harness.provider.calls.map(\.urgency) == [.routine, .now, .now])
    }

    @Test("The panel opening alone, during a refresh of the timer, gets one more after it, for the panel")
    func panelAfterRoutine() async {
        let harness = Harness([.hold])
        await harness.engine.start()
        #expect(await eventually { harness.provider.heldCount == 1 })

        let opening = Task { await harness.engine.setPanelVisible(true) }
        await harness.waitForWaiters(1)
        harness.provider.release(with: .snapshots(1))
        await opening.value

        #expect(harness.provider.calls.map(\.urgency) == [.routine, .now])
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
        #expect(harness.provider.calls.last?.urgency == .now)
        await harness.advanceQuietly(14)
        await harness.advance(1, untilCall: 4)
        #expect(harness.provider.calls.last?.urgency == .routine)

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
        // The account: Microsoft refuses the sign-in of both APIs.
        let harness = Harness(fallback: .fail(OAuthError.reauthenticationRequired))
        harness.official.setFallback(.fail(OAuthError.reauthenticationRequired))
        await harness.started()
        #expect(harness.store.status == .signInRequired)
        // Graph was asked whether it is My Day alone; it was not.
        #expect(harness.official.calls.count == 1)
        #expect(harness.store.snapshot == nil)

        await harness.advanceQuietly(15 * 60)
        #expect(harness.store.status == .signInRequired)

        harness.provider.setFallback(.snapshots(1))
        await harness.engine.refresh(reason: .panelOpened)
        #expect(harness.provider.calls.count == 2)
        #expect(harness.store.status == .synced(at: harness.at(15 * 60)))
        #expect(harness.store.snapshot?.source == .myDay)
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

        #expect(harness.provider.calls.last == .init(day: Harness.tomorrow, urgency: .routine))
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

    // MARK: Writes (§4.6)

    /// A harness whose snapshots hold two open tasks, started, with its
    /// first refresh done.
    private func withTasks(writes: [FakeTaskWriter.Answer] = []) async -> Harness {
        let harness = Harness(writes: writes)
        harness.provider.setTasks([sampleTask("open-1"), sampleTask("open-2")])
        await harness.started()
        return harness
    }

    @Test("A tick is sent at once, and a refresh follows 1.5 s after the answer")
    func tickSent() async {
        let harness = await withTasks()

        harness.store.setCompleted(true, for: sampleTask("open-1"))

        #expect(await eventually { harness.writer.writes == [.init(isCompleted: true, taskID: "open-1")] })
        // The refresh's 1.5 s count from the moment the engine plans it.
        #expect(await eventually { await !harness.engine.isWriting })
        #expect(harness.store.settled.count == 1)
        #expect(harness.provider.updates == [.init(update: .setCompleted(true), taskID: "open-1")])
        await harness.advanceQuietly(1)
        harness.provider.setTasks([sampleTask("open-2"), sampleTask("open-1", completed: true)])
        await harness.advance(0.5, untilCall: 2)
        #expect(harness.store.settled.isEmpty)
        #expect(harness.store.completedTasks.map(\.id) == ["open-1"])
    }

    @Test("An untick sends the open status")
    func untickSent() async {
        let harness = Harness()
        harness.provider.setTasks([sampleTask("done-1", completed: true)])
        await harness.started()

        harness.store.setCompleted(false, for: sampleTask("done-1", completed: true))

        #expect(await eventually { harness.writer.writes == [.init(isCompleted: false, taskID: "done-1")] })
        #expect(harness.store.openTasks.map(\.id) == ["done-1"])
    }

    @Test("A refresh that started before the answer does not bring the old state back")
    func noFlicker() async {
        let harness = await withTasks(writes: [.hold])
        harness.store.setCompleted(true, for: sampleTask("open-1"))
        #expect(await eventually { harness.writer.heldCount == 1 })
        // The timer's refresh starts while the write is out, and reads the
        // feed before the server has the tick.
        harness.provider.script(.hold)
        harness.clock.advance(by: .seconds(60))
        #expect(await eventually { harness.provider.heldCount == 1 })

        harness.writer.release(with: .ok)
        #expect(await eventually { harness.store.settled.count == 1 })
        harness.provider.release(with: .snapshots(1))
        await harness.engine.settled()

        #expect(harness.provider.calls.count == 2)
        #expect(harness.store.completedTasks.map(\.id) == ["open-1"])
        #expect(harness.store.settled.count == 1)
    }

    @Test("Writes go one at a time, oldest first")
    func oneAtATime() async {
        let harness = await withTasks(writes: [.hold])

        harness.store.setCompleted(true, for: sampleTask("open-1"))
        #expect(await eventually { harness.writer.heldCount == 1 })
        harness.store.setCompleted(true, for: sampleTask("open-2"))
        await giveWay()
        #expect(harness.writer.writes.map(\.taskID) == ["open-1"])

        harness.writer.release(with: .ok)
        #expect(await eventually { harness.writer.writes.map(\.taskID) == ["open-1", "open-2"] })
        #expect(await eventually { harness.store.settled.count == 2 })
    }

    @Test("Offline, the tick stays; it goes as soon as the network comes back")
    func offlineThenBack() async {
        let harness = await withTasks(writes: [.fail(URLError(.notConnectedToInternet))])
        await harness.engine.networkChanged(isOnline: false)

        harness.store.setCompleted(true, for: sampleTask("open-1"))

        await harness.writeFailed(1)
        #expect(harness.store.queued.count == 1)
        #expect(harness.store.completedTasks.map(\.id) == ["open-1"])
        #expect(harness.store.status == .offline)
        await giveWay()
        #expect(harness.writer.writes.count == 1)

        // No wait for the backoff's 2 s, even if the refresh that the
        // network's return starts fails: the network itself is back.
        harness.provider.script(.fail(APIError.status(503)))
        await harness.engine.networkChanged(isOnline: true)
        #expect(await eventually { harness.writer.writes.count == 2 })
        #expect(await eventually { harness.provider.calls.count == 2 })
        #expect(await eventually { harness.store.settled.count == 1 })
    }

    @Test("A write that failed for lack of a network goes when a refresh works")
    func offlineThenRefresh() async {
        let harness = await withTasks(writes: [.fail(URLError(.notConnectedToInternet))])
        harness.store.setCompleted(true, for: sampleTask("open-1"))
        await harness.writeFailed(1)

        await harness.engine.refresh(reason: .panelOpened)

        #expect(await eventually { harness.writer.writes.count == 2 })
    }

    @Test("Other failures wait for the backoff: 2 s, then 5 s; Retry-After wins")
    func writeBackoff() async {
        let harness = await withTasks(writes: [
            .fail(APIError.status(503)),
            .fail(URLError(.timedOut)),
            .fail(APIError.status(429, retryAfter: .seconds(30), code: "activityLimitReached")),
        ])
        harness.store.setCompleted(true, for: sampleTask("open-1"))
        await harness.writeFailed(1)

        // A refresh that works does not end this wait: the network was fine.
        await harness.engine.refresh(reason: .panelOpened)
        await harness.advanceQuietlyForWrites(1.5)
        harness.clock.advance(by: .seconds(0.5))
        await harness.writeFailed(2)
        await harness.advanceQuietlyForWrites(4.5)
        harness.clock.advance(by: .seconds(0.5))
        await harness.writeFailed(3)
        // Retry-After: 30 s, not the 15 s of the backoff. A new tick does not
        // cut it short.
        harness.store.setCompleted(true, for: sampleTask("open-2"))
        await harness.advanceQuietlyForWrites(29)
        harness.clock.advance(by: .seconds(1))
        #expect(await eventually { harness.writer.writes.count == 5 })
        #expect(harness.writer.writes.map(\.taskID) == ["open-1", "open-1", "open-1", "open-1", "open-2"])
        #expect(await eventually { harness.store.settled.count == 2 })
    }

    @Test("A task deleted on the phone leaves quietly: no error, a refresh at once")
    func deletedTask() async {
        let harness = await withTasks(writes: [.fail(APIError.status(404, code: "ErrorItemNotFound"))])
        // The phone deleted it.
        harness.provider.setTasks([sampleTask("open-2")])

        harness.store.setCompleted(true, for: sampleTask("open-1"))

        // The refresh comes without waiting 1.5 s, and the task is gone.
        #expect(await eventually { harness.provider.calls.count == 2 })
        await harness.engine.settled()
        #expect(harness.store.openTasks.map(\.id) == ["open-2"])
        #expect(harness.store.completedTasks.isEmpty)
        #expect(harness.store.settled.isEmpty && harness.store.queued.isEmpty)
        #expect(harness.provider.updates == [.init(update: .deleted, taskID: "open-1")])
        #expect(harness.store.status == .synced(at: Harness.start))
    }

    @Test("A write refused for another reason leaves the queue, the row goes back and says so, and the next one goes; Retry sends it again")
    func refusedWrite() async {
        let harness = await withTasks(writes: [.fail(APIError.status(400, code: "invalidRequest"))])

        harness.store.setCompleted(true, for: sampleTask("open-1"))
        harness.store.setCompleted(true, for: sampleTask("open-2"))

        #expect(await eventually { harness.writer.writes.map(\.taskID) == ["open-1", "open-2"] })
        #expect(await eventually { harness.store.settled.count == 1 })
        #expect(harness.store.queued.isEmpty)
        #expect(harness.store.openTasks.map(\.id) == ["open-1"])
        #expect(harness.store.failure(of: sampleTask("open-1")) == .notSaved)
        #expect(harness.provider.updates == [.init(update: .setCompleted(true), taskID: "open-2")])
        // No timer of its own: refused for good.
        #expect(!(await harness.engine.isWaitingToWrite))

        harness.store.retry(sampleTask("open-1"))

        #expect(await eventually { harness.writer.writes.map(\.taskID) == ["open-1", "open-2", "open-1"] })
        #expect(await eventually { harness.store.settled.count == 2 })
        #expect(harness.store.failure(of: sampleTask("open-1")) == nil)
        #expect(harness.store.completedTasks.map(\.id).first == "open-1")
    }

    @Test("Refused after a new token: Sign-in required, the tick stays; a refresh that works sends it")
    func writeNeedsSignIn() async {
        let harness = await withTasks(writes: [.fail(OAuthError.reauthenticationRequired)])

        harness.store.setCompleted(true, for: sampleTask("open-1"))

        #expect(await eventually { harness.store.status == .signInRequired })
        #expect(await eventually { harness.store.queued.count == 1 })
        #expect(harness.store.completedTasks.map(\.id) == ["open-1"])
        // No try of its own: no timer, and putting the tick back in the
        // queue does not wake the engine.
        await giveWay()
        #expect(harness.writer.writes.count == 1)
        #expect(!(await harness.engine.isWaitingToWrite))
        await harness.advance(60, untilCall: 2)
        #expect(await eventually { harness.writer.writes.count == 2 })
        #expect(await eventually { harness.store.settled.count == 1 })
    }

    @Test("Ticks made before the start are sent at the start")
    func queuedBeforeStart() async {
        let harness = Harness()
        harness.store.show(FakeTodayProvider.snapshot(day: Harness.today, call: 0, tasks: [sampleTask("open-1")]))
        harness.store.setCompleted(true, for: sampleTask("open-1"))
        await giveWay()
        #expect(harness.writer.writes.isEmpty)

        await harness.engine.start()

        #expect(await eventually { harness.writer.writes.count == 1 })
    }

    @Test("Stopped while a write is out: nothing more happens, and the write goes again at the next start")
    func stopDuringWrite() async {
        let harness = await withTasks(writes: [.hold])
        harness.store.setCompleted(true, for: sampleTask("open-1"))
        #expect(await eventually { harness.writer.heldCount == 1 })

        await harness.engine.stop()
        harness.writer.release(with: .ok)
        await giveWay()
        #expect(harness.store.settled.isEmpty)
        #expect(harness.provider.updates.isEmpty)

        await harness.engine.start()
        #expect(await eventually { harness.writer.writes.count == 2 })
        #expect(await eventually { harness.store.settled.count == 1 })
        #expect(Set(harness.writer.writes) == [.init(isCompleted: true, taskID: "open-1")])
    }

    // MARK: New tasks (§4.6, step 4.3)

    /// The default list of the fake writer, where new tasks go.
    private static let defaultList = FakeTaskWriter.defaultListID

    @Test("A new task is created in the default list, then put at the top of My Day today, in one write")
    func addSent() async throws {
        let harness = Harness()
        let lower = harness.at(-7200)
        let top = harness.at(-3600)
        harness.provider.setTasks([orderedTask("open-1", order: top), orderedTask("open-2", order: lower)])
        await harness.started()

        harness.store.add(title: "Task 9")

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(harness.writer.creates == ["Task 9"])
        // The day it is at sending, and an hour above the top (decision 27).
        #expect(await harness.myDay.writes == [.init(
            day: Harness.today,
            order: top.addingTimeInterval(3600),
            taskID: "server-1",
            listID: Self.defaultList
        )])
        #expect(await eventually { await !harness.engine.isWriting })
        #expect(harness.store.settled.count == 1)
        #expect(harness.store.openTasks.map(\.id) == ["server-1", "open-1", "open-2"])
        // Nothing the provider keeps is about a new task.
        #expect(harness.provider.updates.isEmpty)

        // The refresh 1.5 s later brings it from My Day: shown once.
        await harness.advanceQuietly(1)
        harness.provider.setTasks([
            orderedTask("server-1", order: top.addingTimeInterval(3600)),
            orderedTask("open-1", order: top),
            orderedTask("open-2", order: lower),
        ])
        await harness.advance(0.5, untilCall: 2)
        #expect(harness.store.settled.isEmpty)
        #expect(harness.store.openTasks.map(\.id) == ["server-1", "open-1", "open-2"])
    }

    @Test("A new task goes to the list chosen when it was added, and into My Day from there; another choice later does not move it")
    func addInChosenList() async {
        let harness = Harness()
        harness.preferences.newTaskList = TaskList(id: "fake-id-0007", name: "List 7", wellKnown: nil)
        harness.store.add(title: "Task 9")
        harness.preferences.newTaskList = nil
        harness.store.add(title: "Task 10")

        await harness.started()

        #expect(await eventually { await harness.myDay.writes.count == 2 })
        #expect(harness.writer.creates == ["Task 9", "Task 10"])
        #expect(harness.writer.createLists == ["fake-id-0007", nil])
        #expect(await harness.myDay.writes.map(\.listID) == ["fake-id-0007", Self.defaultList])
        #expect(await harness.myDay.writes.map(\.taskID) == ["server-1", "server-2"])
    }

    @Test("With no ordered task in My Day, a new task goes an hour above now")
    func addToEmptyMyDay() async {
        let harness = Harness()
        harness.provider.setTasks([sampleTask("due-1")])
        await harness.started()

        harness.store.add(title: "Task 9")

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(await harness.myDay.writes.first?.order == harness.at(3600))
    }

    @Test("Two quick adds keep their order: the second goes above the first, before any refresh")
    func twoAdds() async {
        let harness = Harness()
        await harness.started()

        harness.store.add(title: "Task 9")
        harness.store.add(title: "Task 10")

        #expect(await eventually { await harness.myDay.writes.count == 2 })
        #expect(harness.writer.creates == ["Task 9", "Task 10"])
        let writes = await harness.myDay.writes
        #expect(writes.map(\.taskID) == ["server-1", "server-2"])
        #expect(writes.map(\.order) == [harness.at(3600), harness.at(7200)])
        #expect(harness.store.openTasks.map(\.title) == ["Task 10", "Task 9"])
        // Still no refresh: the 1.5 s have not passed.
        #expect(harness.provider.calls.count == 1)
    }

    @Test("When My Day fails for a while, only that step is tried again, and the row stays")
    func addToMyDayRetried() async {
        let harness = Harness()
        await harness.started()
        await harness.myDay.scriptWrites([APIError.status(503)])

        harness.store.add(title: "Task 9")

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(await eventually { await harness.engine.isWaitingToWrite })
        #expect(harness.store.queued.first?.taskID == "server-1")
        #expect(harness.store.openTasks.map(\.id) == ["server-1"])
        harness.clock.advance(by: .seconds(2))
        #expect(await eventually { await harness.myDay.writes.count == 2 })
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.map(\.taskID) == ["server-1", "server-1"])
        #expect(await eventually { harness.store.settled.count == 1 })
    }

    @Test("When Graph fails for a while, the create is tried again whole")
    func createRetried() async {
        let harness = Harness(writes: [.fail(APIError.status(503))])
        await harness.started()

        harness.store.add(title: "Task 9")

        #expect(await eventually { harness.writer.creates.count == 1 })
        #expect(await eventually { await harness.engine.isWaitingToWrite })
        #expect(await harness.myDay.writes.isEmpty)
        #expect(harness.store.openTasks.map(\.title) == ["Task 9"])
        harness.clock.advance(by: .seconds(2))
        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(harness.writer.creates == ["Task 9", "Task 9"])
        #expect(await harness.myDay.writes.first?.taskID == "server-2")
    }

    @Test("A create Graph refuses stays on screen, saying so, without the changes made to it, and the next operation goes", arguments: [400, 404])
    func createRefused(status: Int) async throws {
        let harness = await withTasks(writes: [.fail(APIError.status(status))])

        harness.store.add(title: "Task 9")
        harness.store.setCompleted(true, for: try #require(harness.store.openTasks.first))
        harness.store.setCompleted(true, for: sampleTask("open-1"))

        #expect(await eventually { harness.writer.writes.map(\.taskID) == ["open-1"] })
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.isEmpty)
        let row = try #require(harness.store.openTasks.first)
        #expect(row.title == "Task 9" && !row.isCompleted)
        #expect(harness.store.failure(of: row) == .notSaved)
        // A 404 to a create is about the list: no task was deleted, nothing
        // to refresh at once.
        #expect(harness.provider.updates == [.init(update: .setCompleted(true), taskID: "open-1")])
        await giveWay()
        #expect(harness.provider.calls.count == 1)
    }

    @Test("A task My Day refuses for good stays, as not in My Day; Retry asks My Day again, without creating the task again")
    func addToMyDayRefused() async throws {
        let harness = Harness()
        await harness.started()
        await harness.myDay.scriptWrites([APIError.status(400, code: "invalidRequest")])

        harness.store.add(title: "Task 9")

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(await eventually { await !harness.engine.isWriting })
        #expect(harness.store.queued.isEmpty && harness.store.settled.isEmpty && harness.store.sending == nil)
        let row = try #require(harness.store.openTasks.first)
        #expect(row.id == "server-1" && row.title == "Task 9")
        #expect(harness.store.failure(of: row) == .notInMyDay)
        await giveWay()
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.count == 1)

        harness.store.retry(row)

        #expect(await eventually { await harness.myDay.writes.count == 2 })
        #expect(await eventually { harness.store.settled.count == 1 })
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.map(\.taskID) == ["server-1", "server-1"])
        #expect(harness.store.failure(of: row) == nil)
    }

    @Test("A task deleted between its creation and My Day leaves quietly, with a refresh at once")
    func createdThenDeleted() async {
        let harness = Harness()
        await harness.started()
        await harness.myDay.scriptWrites([APIError.status(404, code: "ErrorItemNotFound")])

        harness.store.add(title: "Task 9")

        #expect(await eventually { harness.provider.calls.count == 2 })
        await harness.engine.settled()
        #expect(harness.store.openTasks.isEmpty)
        #expect(harness.store.settled.isEmpty && harness.store.queued.isEmpty)
        #expect(harness.provider.updates == [.init(update: .deleted, taskID: "server-1")])
    }

    @Test("A tick on a new task waits for the server's ID, and goes there")
    func tickNewTask() async throws {
        let harness = Harness()
        await harness.started()

        harness.store.add(title: "Task 9")
        harness.store.setCompleted(true, for: try #require(harness.store.openTasks.first))

        #expect(await eventually { harness.writer.writes == [.init(isCompleted: true, taskID: "server-1")] })
        #expect(await harness.myDay.writes.map(\.taskID) == ["server-1"])
        #expect(await eventually { harness.store.settled.count == 2 })
        #expect(harness.store.completedTasks.map(\.id) == ["server-1"])
    }

    @Test("A task added before midnight and sent after goes to the new day")
    func addAcrossMidnight() async {
        let harness = Harness(writes: [.hold])
        await harness.started()

        harness.store.add(title: "Task 9")
        #expect(await eventually { harness.writer.heldCount == 1 })
        // 09:00 in Paris, then 16 hours later: 01:00 the next day.
        harness.clock.advance(by: .seconds(16 * 3600))
        harness.writer.release(with: .ok)

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(await harness.myDay.writes.first?.day == Harness.tomorrow)
        #expect(await harness.myDay.writes.first?.order == harness.at(17 * 3600))
    }

    @Test("The order written yesterday does not count today: the first task of an empty My Day goes an hour above now")
    func orderOfYesterday() async {
        let harness = Harness()
        await harness.started()
        harness.store.add(title: "Task 9")
        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(await eventually { await !harness.engine.isWriting })

        // 09:00 in Paris, then 16 hours later: 01:00 the next day.
        harness.clock.advance(by: .seconds(16 * 3600))
        harness.store.add(title: "Task 10")

        #expect(await eventually { await harness.myDay.writes.count == 2 })
        let second = await harness.myDay.writes.last
        #expect(second?.day == Harness.tomorrow)
        #expect(second?.order == harness.at(17 * 3600))
    }

    @Test("Stopped once Graph has created the task: the next start puts it in My Day without creating it again")
    func stopAfterCreate() async {
        let harness = Harness(writes: [.hold])
        await harness.started()
        harness.store.add(title: "Task 9")
        #expect(await eventually { harness.writer.heldCount == 1 })

        await harness.engine.stop()
        harness.writer.release(with: .ok)
        #expect(await eventually { harness.store.sending?.taskID == "server-1" })
        await giveWay()
        #expect(await harness.myDay.writes.isEmpty)

        await harness.engine.start()
        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.first?.taskID == "server-1")
        #expect(await eventually { harness.store.settled.count == 1 })
    }

    // MARK: Outbox, ambiguous creates, 24 hours (§4.6, step 4.4)

    @Test("Changes not sent when the app quits show at the next launch, and are sent then")
    func outboxAcrossQuit() async {
        let first = await withTasks(writes: [.fail(URLError(.notConnectedToInternet))])
        first.store.setCompleted(true, for: sampleTask("open-1"))
        await first.writeFailed(1)
        // Queued behind the tick, which waits for the network.
        first.store.add(title: "Task 9")
        await first.engine.stop()

        let second = Harness(relaunching: first)
        second.provider.setTasks([sampleTask("open-2"), sampleTask("open-1", completed: true)])
        // At once, from the two files, before any refresh.
        #expect(second.store.completedTasks.map(\.id) == ["open-1"])
        #expect(second.store.openTasks.map(\.title) == ["Task 9", "open-2"])
        await second.started()

        #expect(await eventually { await second.myDay.writes.count == 1 })
        #expect(second.writer.writes == [.init(isCompleted: true, taskID: "open-1"), .init(isCompleted: true, taskID: "open-1")])
        #expect(second.writer.creates == ["Task 9"])
        #expect(await eventually { second.store.settled.count == 2 })
        // Answered for good: nothing left in the outbox, and no file.
        #expect(!second.folder.fileNames.contains("outbox.json"))
    }

    @Test("A task added offline, then the app quit: at the next launch it is created once, with no search")
    func addOfflineThenQuit() async {
        let first = Harness(writes: [.fail(URLError(.notConnectedToInternet))])
        await first.started()
        first.store.add(title: "Task 9")
        await first.createFailed(1)
        // The request never reached Graph: nothing to look for later.
        #expect(Outbox(directory: first.folder.url).load().map(\.maybeCreatedSince) == [nil])
        await first.engine.stop()

        let second = Harness(relaunching: first)
        await second.started()

        #expect(await eventually { await second.myDay.writes.count == 1 })
        #expect(second.writer.serverTasks == [FakeTaskWriter.created(2)])
        #expect(second.writer.lookups.isEmpty)
        #expect(await second.myDay.writes.first?.taskID == "server-2")
    }

    @Test("A create whose answer was lost after Graph made the task: the next try finds it and does not create another")
    func lostAnswerFound() async {
        let harness = Harness(writes: [.appliedThenFail(URLError(.timedOut))])
        await harness.started()

        harness.store.add(title: "Task 9")
        await harness.createFailed(1)
        #expect(harness.store.queued.first?.maybeCreatedSince == Harness.start)
        harness.clock.advance(by: .seconds(2))

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        // Asked from a minute before the request: room for the clocks.
        #expect(harness.writer.lookups == [.init(title: "Task 9", since: harness.at(-60))])
        #expect(harness.writer.creates == ["Task 9"])
        #expect(harness.writer.serverTasks == [FakeTaskWriter.created(1)])
        #expect(await harness.myDay.writes.first?.taskID == "server-1")
        #expect(await eventually { harness.store.settled.count == 1 })
        #expect(harness.store.openTasks.map(\.id) == ["server-1"])
    }

    @Test("A create whose answer was lost is looked for in the list it was added for")
    func lostAnswerInChosenList() async {
        let harness = Harness(writes: [.appliedThenFail(URLError(.timedOut))])
        harness.preferences.newTaskList = TaskList(id: "fake-id-0007", name: "List 7", wellKnown: nil)
        await harness.started()

        harness.store.add(title: "Task 9")
        await harness.createFailed(1)
        // Chosen again before the retry: the task keeps its list.
        harness.preferences.newTaskList = nil
        harness.clock.advance(by: .seconds(2))

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(harness.writer.lookups == [.init(title: "Task 9", since: harness.at(-60), listID: "fake-id-0007")])
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.first?.listID == "fake-id-0007")
    }

    @Test("A create whose answer was lost before Graph made it is created on the next try; every search starts at the first request")
    func lostAnswerAbsent() async {
        let harness = Harness(writes: [
            .fail(URLError(.timedOut)),
            // The second try: the search finds nothing, the create fails again.
            .ok, .fail(APIError.status(504)),
        ])
        await harness.started()

        harness.store.add(title: "Task 9")
        await harness.createFailed(1)
        harness.clock.advance(by: .seconds(2))
        await harness.createFailed(2)
        harness.clock.advance(by: .seconds(5))

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(harness.writer.lookups == [
            .init(title: "Task 9", since: harness.at(-60)),
            .init(title: "Task 9", since: harness.at(-60)),
        ])
        #expect(harness.writer.creates.count == 3)
        #expect(harness.writer.serverTasks == [FakeTaskWriter.created(3)])
        #expect(await harness.myDay.writes.first?.taskID == "server-3")
    }

    @Test("When the search fails, nothing is created: the search is tried again")
    func lookupFails() async {
        let harness = Harness(writes: [
            .appliedThenFail(URLError(.networkConnectionLost)),
            .fail(URLError(.timedOut)),
        ])
        await harness.started()

        harness.store.add(title: "Task 9")
        await harness.createFailed(1)
        harness.clock.advance(by: .seconds(2))
        #expect(await eventually { harness.writer.lookups.count == 1 })
        #expect(await eventually { await harness.engine.isWaitingToWrite })
        #expect(harness.writer.creates.count == 1)
        harness.clock.advance(by: .seconds(5))

        #expect(await eventually { await harness.myDay.writes.count == 1 })
        #expect(harness.writer.lookups.count == 2)
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.first?.taskID == "server-1")
    }

    @Test("The app quit while a create was out: the outbox says so, and the next launch finds the task instead of creating it again")
    func quitDuringCreate() async {
        let first = Harness(writes: [.hold])
        await first.started()
        first.store.add(title: "Task 9")
        #expect(await eventually { first.writer.heldCount == 1 })
        // Written before the request left.
        #expect(Outbox(directory: first.folder.url).load().map(\.maybeCreatedSince) == [Harness.start])

        // The app is gone; Graph makes the task all the same.
        await first.engine.stop()
        first.writer.release(with: .appliedThenFail(URLError(.cancelled)))
        await giveWay()

        let second = Harness(relaunching: first)
        await second.started()

        #expect(await eventually { await second.myDay.writes.count == 1 })
        #expect(second.writer.creates == ["Task 9"])
        #expect(second.writer.lookups == [.init(title: "Task 9", since: second.at(-60))])
        #expect(await second.myDay.writes.first?.taskID == "server-1")
        #expect(await eventually { second.store.settled.count == 1 })
        #expect(!second.folder.fileNames.contains("outbox.json"))
    }

    @Test("A change 24 hours old is dropped unsent, and the panel is told; one a second younger goes")
    func olderThanADay() async throws {
        let earlier = Harness()
        let day: TimeInterval = 24 * 3600
        try Outbox(directory: earlier.folder.url).save([
            PendingOperation(.complete(taskID: "open-1", listID: "fake-id-0001"), at: Harness.start.addingTimeInterval(-day)),
            PendingOperation(.complete(taskID: "open-2", listID: "fake-id-0001"), at: Harness.start.addingTimeInterval(-day + 1)),
        ])
        let harness = Harness(relaunching: earlier)
        harness.provider.setTasks([sampleTask("open-1"), sampleTask("open-2")])
        #expect(!harness.store.hasExpiredChanges)

        await harness.started()

        #expect(await eventually { harness.store.settled.count == 1 })
        #expect(harness.writer.writes == [.init(isCompleted: true, taskID: "open-2")])
        #expect(harness.store.hasExpiredChanges)
        #expect(harness.store.openTasks.map(\.id) == ["open-1"])
        #expect(!harness.folder.fileNames.contains("outbox.json"))
    }

    @Test("A change that keeps failing for 24 hours is given up at its next try")
    func failingForADay() async {
        let harness = await withTasks(writes: [.fail(URLError(.notConnectedToInternet))])
        harness.store.setCompleted(true, for: sampleTask("open-1"))
        await harness.writeFailed(1)

        harness.clock.advance(by: .seconds(24 * 3600))

        #expect(await eventually { harness.store.hasExpiredChanges })
        #expect(harness.writer.writes.count == 1)
        #expect(harness.store.queued.isEmpty && harness.store.sending == nil)
        #expect(harness.store.openTasks.map(\.id) == ["open-1", "open-2"])
    }

    // MARK: Sources and the official fallback (§4.4, step 6.2)

    /// A failure of the feed that a retry will not fix: the endpoint is gone.
    private static let feedGone = APIError.status(404, code: "invalidRequest")

    /// A harness whose feed has failed three times in a row, so that it
    /// lists tasks by due date since `at(7)`: the backoff tried again 2 s,
    /// then 5 s after the first failure.
    private func fallenBack() async -> Harness {
        let harness = Harness(fallback: .fail(Self.feedGone))
        await harness.started()
        await harness.advance(2, untilCall: 2)
        await harness.advance(5, untilCall: 3)
        return harness
    }

    @Test("Three failures of the feed that a retry will not fix switch to the tasks by due date, in the same refresh; two do not")
    func threeFailuresSwitch() async {
        let harness = Harness(fallback: .fail(Self.feedGone))
        await harness.started()
        await harness.advance(2, untilCall: 2)
        // Two: the last snapshot stays, the indicator says the error.
        #expect(harness.official.calls.isEmpty)
        #expect(harness.store.status == .failing(nextTry: harness.at(7)))

        await harness.advance(5, untilCall: 3)

        #expect(harness.official.calls == [.init(day: Harness.today, urgency: .routine)])
        #expect(harness.store.snapshot?.source == .dueDateFallback)
        #expect(harness.store.snapshot?.fetchedAt == FakeTodayProvider.snapshot(day: Harness.today, call: 1).fetchedAt)
        #expect(harness.store.status == .synced(at: harness.at(7)))
        // From now on, the official source alone, every 5 minutes while the
        // panel is closed: each read costs a request per list.
        await harness.advanceQuietly(299)
        await harness.advance(1, untilOfficialCall: 2)
        #expect(harness.provider.calls.count == 3)
        #expect(harness.store.snapshot?.source == .dueDateFallback)
    }

    @Test("Failures a retry may fix never switch, and do not break a run of the others", arguments: [
        APIError.status(503) as any Error,
        APIError.status(429, retryAfter: nil, code: "activityLimitReached"),
        URLError(.timedOut),
        URLError(.notConnectedToInternet),
    ])
    func transientNeverSwitches(error: any Error) async {
        let harness = Harness(fallback: .fail(error))
        await harness.started()
        // Six in a row, along the backoff: 2 s, 5 s, 15 s, 60 s, 5 minutes.
        for (call, wait) in zip(2..., [2.0, 5, 15, 60, 300]) {
            await harness.advance(wait, untilCall: call)
        }
        #expect(harness.official.calls.isEmpty)

        // Between two failures that count, one that does not: three that
        // count are still three in a row.
        harness.provider.script(.fail(Self.feedGone), .fail(error), .fail(Self.feedGone), .fail(Self.feedGone))
        await harness.advance(300, untilCall: 7)
        await harness.advance(300, untilCall: 8)
        await harness.advance(300, untilCall: 9)
        #expect(harness.official.calls.isEmpty)
        await harness.advance(300, untilCall: 10)
        #expect(harness.official.calls.count == 1)
        #expect(harness.store.snapshot?.source == .dueDateFallback)
    }

    @Test("A read of the feed that works starts the count again")
    func successResetsCount() async {
        let harness = Harness([.fail(Self.feedGone), .fail(Self.feedGone), .snapshots(1), .fail(Self.feedGone), .fail(Self.feedGone)])
        await harness.started()
        await harness.advance(2, untilCall: 2)
        await harness.advance(5, untilCall: 3)
        #expect(harness.store.snapshot?.source == .myDay)
        await harness.advance(60, untilCall: 4)
        await harness.advance(2, untilCall: 5)

        #expect(harness.official.calls.isEmpty)
        #expect(harness.store.snapshot?.source == .myDay)
    }

    @Test("The feed is tried again 30 minutes after the switch, then every 30 minutes; the first try that works brings My Day back")
    func probe() async {
        let harness = await fallenBack()
        #expect(harness.official.calls.count == 1)

        // Five polls of the official source, then the sixth, 30 minutes
        // after the switch, tries the feed first; it fails, and the official
        // source is read in the same refresh.
        for call in 2...6 {
            await harness.advance(300, untilOfficialCall: call)
        }
        #expect(harness.provider.calls.count == 3)
        await harness.advance(300, untilCall: 4)
        #expect(await eventually { harness.official.calls.count == 7 })
        await harness.engine.settled()
        #expect(harness.store.snapshot?.source == .dueDateFallback)
        #expect(harness.store.status == .synced(at: harness.at(7 + 1800)))

        // The next try comes 30 minutes after that one, and works.
        harness.provider.setFallback(.snapshots(1))
        for call in 8...12 {
            await harness.advance(300, untilOfficialCall: call)
        }
        await harness.advance(300, untilCall: 5)
        #expect(harness.official.calls.count == 12)
        #expect(harness.store.snapshot?.source == .myDay)
        // My Day again: a poll every 60 s, of the feed.
        await harness.advance(60, untilCall: 6)
        #expect(harness.official.calls.count == 12)
    }

    @Test("Chosen in the settings, the tasks due today and overdue are read alone; back to My Day, the feed is read at once")
    func chosenSource() async {
        let harness = Harness(source: .dueDate)
        await harness.started()

        #expect(harness.provider.calls.isEmpty)
        #expect(harness.official.calls == [.init(day: Harness.today, urgency: .routine)])
        #expect(harness.store.snapshot?.source == .dueDate)
        #expect(harness.store.status == .synced(at: Harness.start))
        // With the panel closed, every 5 minutes; open, every 15 s.
        await harness.advanceQuietly(299)
        await harness.advance(1, untilOfficialCall: 2)
        await harness.engine.setPanelVisible(true)
        #expect(harness.official.calls.last == .init(day: Harness.today, urgency: .now))
        await harness.advance(15, untilOfficialCall: 4)

        await harness.engine.setSource(.myDay)
        #expect(await eventually { harness.provider.calls.count == 1 })
        await harness.engine.settled()
        #expect(harness.store.snapshot?.source == .myDay)

        // The same choice again changes nothing.
        await harness.engine.setSource(.myDay)
        await giveWay()
        #expect(harness.provider.calls.count == 1)

        await harness.engine.setSource(.dueDate)
        #expect(await eventually { harness.official.calls.count == 5 })
        await harness.engine.settled()
        #expect(harness.store.snapshot?.source == .dueDate)
        #expect(harness.provider.calls.count == 1)
    }

    @Test("Choosing My Day during the fallback, or a new session, tries the feed at once")
    func freshStart() async {
        let harness = await fallenBack()

        await harness.engine.setSource(.dueDate)
        await harness.engine.settled()
        await harness.engine.setSource(.myDay)
        #expect(await eventually { harness.provider.calls.count == 4 })
        await harness.engine.settled()

        // That one failed: one in a row, not four. Two more, then the switch.
        #expect(harness.official.calls.count == 2)
        await harness.advance(2, untilCall: 5)
        #expect(harness.official.calls.count == 2)

        await harness.engine.stop()
        await harness.started()
        #expect(harness.provider.calls.count == 6)
        #expect(harness.official.calls.count == 2)
    }

    @Test("The feed's sign-in refused while Graph's works: the tasks by due date at once, no sign-in asked; three times switch")
    func myDaySignInRefused() async {
        // A consent of the undocumented API alone (§4.3).
        let harness = Harness(fallback: .fail(OAuthError.reauthenticationRequired))
        await harness.started()

        #expect(harness.official.calls.count == 1)
        #expect(harness.store.snapshot?.source == .dueDateFallback)
        #expect(harness.store.status == .synced(at: Harness.start))
        // Not switched yet: the feed is tried at the next poll, a minute later.
        await harness.advance(60, untilCall: 2)
        #expect(harness.official.calls.count == 2)
        await harness.advance(60, untilCall: 3)
        #expect(harness.official.calls.count == 3)
        // Switched: the official source alone, every 5 minutes.
        await harness.advanceQuietly(299)
        await harness.advance(1, untilOfficialCall: 4)
        #expect(harness.provider.calls.count == 3)
    }

    @Test("While the panel lists tasks by due date, a new task is created, then given today's date, not put in My Day")
    func addInFallback() async throws {
        let harness = Harness(source: .dueDate)
        await harness.started()

        harness.store.add(title: "Task 9")

        // On screen at once, due today, at the top.
        let row = try #require(harness.store.openTasks.first)
        #expect(row.title == "Task 9")
        #expect(row.dueDay == Harness.today)
        #expect(!row.isInMyDay)
        #expect(await eventually { harness.writer.dueDays.count == 1 })
        #expect(harness.writer.creates == ["Task 9"])
        #expect(harness.writer.dueDays == [.init(day: Harness.today, taskID: "server-1", listID: Self.defaultList)])
        #expect(await harness.myDay.writes.isEmpty)
        #expect(await eventually { harness.store.settled.count == 1 })
    }

    @Test("A new task My Day refused gets today's date at its retry, once the panel lists tasks by due date")
    func retryInFallback() async {
        let harness = Harness()
        await harness.started()
        await harness.myDay.scriptWrites([APIError.status(400, code: "invalidRequest")])
        harness.store.add(title: "Task 9")
        #expect(await eventually { harness.store.failure(of: sampleTask("server-1")) == .notInMyDay })

        await harness.engine.setSource(.dueDate)
        await harness.engine.settled()
        // "Retry" no longer asks My Day: the row only says it was not saved.
        #expect(harness.store.failure(of: sampleTask("server-1")) == .notSaved)
        harness.store.retry(sampleTask("server-1"))

        #expect(await eventually { harness.writer.dueDays.map(\.taskID) == ["server-1"] })
        #expect(harness.writer.creates == ["Task 9"])
        #expect(await harness.myDay.writes.count == 1)
        #expect(await eventually { harness.store.failure(of: sampleTask("server-1")) == nil })
    }

    @Test("A confirmed tick or a deletion is handed to both sources")
    func bothSourcesLearn() async {
        let harness = await withTasks(writes: [.ok, .fail(APIError.status(404, code: "ErrorItemNotFound"))])

        harness.store.setCompleted(true, for: sampleTask("open-1"))
        harness.store.setCompleted(true, for: sampleTask("open-2"))

        let expected: [FakeTodayProvider.Update] = [
            .init(update: .setCompleted(true), taskID: "open-1"),
            .init(update: .deleted, taskID: "open-2"),
        ]
        #expect(await eventually { harness.official.updates == expected })
        #expect(harness.provider.updates == expected)
    }

    // MARK: Resilience (step 6.6, docs/test-matrix.md)

    /// A harness started at 0 s, then offline: the Mac says so, and five
    /// refreshes of the timer fail for lack of a network (at 60 s, then
    /// after the backoff's 2, 5, 15 and 60 s). Returns at 142 s, the next
    /// try 5 minutes away.
    private func offlineAfterFiveFailures() async -> Harness {
        let harness = Harness()
        await harness.started()
        harness.provider.setFallback(.fail(URLError(.notConnectedToInternet)))
        await harness.engine.networkChanged(isOnline: false)
        for (call, wait) in [60.0, 2, 5, 15, 60].enumerated() {
            await harness.advance(wait, untilCall: call + 2)
        }
        #expect(harness.store.status == .offline)
        return harness
    }

    @Test("Ten minutes offline, then back: Offline throughout, and the refresh of the return says Syncing, not the watchdog's orange")
    func tenMinutesOffline() async {
        let harness = await offlineAfterFiveFailures()
        await harness.advance(300, untilCall: 7)
        // Ten minutes after the last success: the watchdog has tripped, but
        // the Mac says it is offline, and so does the indicator.
        harness.clock.advance(by: .seconds(158))
        #expect(await eventually { await harness.engine.watchdogTripped })
        #expect(harness.store.status == .offline)

        harness.provider.script(.hold)
        await harness.engine.networkChanged(isOnline: true)
        #expect(await eventually { harness.provider.heldCount == 1 })
        #expect(harness.store.status == .syncing)
        harness.provider.release(with: .snapshots(1))
        await harness.engine.settled()

        #expect(harness.store.status == .synced(at: harness.at(600)))
        // The watchdog counts from the return.
        harness.provider.setFallback(.fail(URLError(.timedOut)))
        await harness.advance(60, untilCall: 9)
        harness.clock.advance(by: .seconds(538))
        await giveWay()
        #expect(await !harness.engine.watchdogTripped)
    }

    @Test("Back online, the backoff starts again from 2 s: a failure right after the return does not wait 5 minutes")
    func backoffAfterReturn() async {
        let harness = await offlineAfterFiveFailures()

        harness.provider.script(.fail(URLError(.timedOut)))
        await harness.engine.networkChanged(isOnline: true)
        #expect(await eventually { harness.provider.calls.count == 7 })
        await harness.engine.settled()

        #expect(harness.store.status == .failing(nextTry: harness.at(144)))
        harness.provider.setFallback(.snapshots(1))
        await harness.advance(2, untilCall: 8)
        #expect(harness.store.status == .synced(at: harness.at(144)))
    }

    @Test("A refresh that left while offline and fails after the return is followed by one more, which works")
    func refreshUnderWayAtReturn() async {
        let harness = Harness([.snapshots(1), .hold])
        await harness.started()
        await harness.engine.networkChanged(isOnline: false)
        harness.clock.advance(by: .seconds(60))
        #expect(await eventually { harness.provider.heldCount == 1 })

        await harness.engine.networkChanged(isOnline: true)
        harness.provider.release(with: .fail(URLError(.notConnectedToInternet)))
        await harness.engine.settled()

        #expect(harness.provider.calls.count == 3)
        #expect(harness.store.status == .synced(at: harness.at(60)))
    }

    @Test("Back online, a write that waited for the network goes, and if it fails again, waits 2 s, not the 5 minutes of the time offline")
    func writeBackoffAfterReturn() async {
        let offline = FakeTaskWriter.Answer.fail(URLError(.notConnectedToInternet))
        let harness = await withTasks(writes: Array(repeating: offline, count: 5) + [.fail(URLError(.timedOut))])
        harness.provider.setFallback(.fail(URLError(.notConnectedToInternet)))
        await harness.engine.networkChanged(isOnline: false)
        harness.store.setCompleted(true, for: sampleTask("open-1"))
        await harness.writeFailed(1)
        for (count, wait) in [2.0, 5, 15, 60].enumerated() {
            harness.clock.advance(by: .seconds(wait))
            await harness.writeFailed(count + 2)
        }

        harness.provider.setFallback(.snapshots(1))
        await harness.engine.networkChanged(isOnline: true)
        await harness.writeFailed(6)
        await harness.advanceQuietlyForWrites(1.5)
        harness.clock.advance(by: .seconds(0.5))

        #expect(await eventually { harness.writer.writes.count == 7 })
        #expect(await eventually { harness.store.settled.count == 1 })
    }

    @Test("The feed's host out of reach while Graph answers: the tasks by due date at once; three times switch; unblocked, the probe brings My Day back", arguments: [
        URLError(.cannotConnectToHost), URLError(.cannotFindHost), URLError(.dnsLookupFailed),
    ])
    func myDayOutOfReach(error: URLError) async {
        // Substrate blocked in /etc/hosts, or by a filter of the network.
        let harness = Harness(fallback: .fail(error))
        await harness.started()

        #expect(harness.official.calls.count == 1)
        #expect(harness.store.snapshot?.source == .dueDateFallback)
        #expect(harness.store.status == .synced(at: Harness.start))
        // Not switched yet: the feed is tried at the next poll, a minute later.
        await harness.advance(60, untilCall: 2)
        #expect(harness.official.calls.count == 2)
        await harness.advance(60, untilCall: 3)
        #expect(harness.official.calls.count == 3)
        // Switched at 120 s: the official source alone, every 5 minutes.
        await harness.advanceQuietly(299)
        await harness.advance(1, untilOfficialCall: 4)
        #expect(harness.provider.calls.count == 3)

        // Unblocked: the probe, 30 minutes after the switch, finds the feed.
        harness.provider.setFallback(.snapshots(1))
        await harness.advance(1500, untilCall: 4)
        #expect(harness.store.snapshot?.source == .myDay)
    }

    @Test("The feed's host out of reach and Graph failing too: the network, which never switches; a Mac offline does not ask Graph")
    func outOfReachWithGraph() async {
        let harness = Harness(fallback: .fail(URLError(.cannotFindHost)))
        harness.official.setFallback(.fail(URLError(.cannotFindHost)))
        await harness.started()

        #expect(harness.official.calls.count == 1)
        #expect(harness.store.status == .failing(nextTry: harness.at(2)))
        for (call, wait) in [2.0, 5, 15, 60].enumerated() {
            await harness.advance(wait, untilCall: call + 2)
        }
        // Five failures, none counted: the feed is still asked first.
        #expect(harness.official.calls.count == 5)

        await harness.engine.networkChanged(isOnline: false)
        await harness.advance(300, untilCall: 6)
        #expect(harness.official.calls.count == 5)
        #expect(harness.store.status == .offline)
    }

    @Test("A timeout or a lost connection of the feed never asks Graph", arguments: [
        URLError(.timedOut), URLError(.networkConnectionLost), URLError(.secureConnectionFailed),
    ])
    func slowFeedAsksNothing(error: URLError) async {
        let harness = Harness(fallback: .fail(error))
        await harness.started()
        for (call, wait) in [2.0, 5, 15].enumerated() {
            await harness.advance(wait, untilCall: call + 2)
        }

        #expect(harness.official.calls.isEmpty)
        #expect(harness.store.snapshot == nil)
    }

    @Test("Thirty ticks in thirty seconds, one throttled: each sent once, in order, after the server's wait; every tick on screen throughout")
    func thirtyTicks() async {
        let ids = (1...30).map { "open-\($0)" }
        let throttled = APIError.status(429, retryAfter: .seconds(30), code: "activityLimitReached")
        // The tenth write is throttled; every other one is done.
        let harness = Harness(writes: Array(repeating: .ok, count: 9) + [.fail(throttled)])
        harness.provider.setTasks(ids.map { sampleTask($0) })
        await harness.started()
        /// What the server holds: every tick sent, but the throttled one.
        func showServer() {
            let done = Set(harness.writer.writes.enumerated().filter { $0.offset != 9 }.map(\.element.taskID))
            harness.provider.setTasks(ids.map { sampleTask($0, completed: done.contains($0)) })
        }

        for (index, id) in ids.enumerated() {
            harness.store.setCompleted(true, for: sampleTask(id))
            await giveWay()
            showServer()
            harness.clock.advance(by: .seconds(1))
            await giveWay()
            // No refresh brings a tick back, whatever came of its write.
            #expect(harness.store.completedTasks.count == index + 1, "after tick \(index + 1)")
        }
        // The throttled write waits its 30 s; the 20 ticks after it queue.
        #expect(harness.writer.writes.count == 10)

        harness.clock.advance(by: .seconds(15))
        #expect(await eventually { harness.writer.writes.count == 31 })
        let sent = harness.writer.writes.map(\.taskID)
        #expect(sent == Array(ids[0..<10]) + [ids[9]] + Array(ids[10...]))
        #expect(harness.writer.writes.allSatisfy { $0.isCompleted })
        #expect(await eventually { await !harness.engine.isWriting })

        showServer()
        harness.clock.advance(by: .seconds(1.5))
        #expect(await eventually { harness.store.settled.isEmpty })
        #expect(harness.store.queued.isEmpty)
        #expect(harness.store.completedTasks.count == 30)
        // No loop: nothing is sent again, and the refreshes did not follow
        // each write.
        await harness.advanceQuietlyForWrites(600)
        #expect(harness.writer.writes.count == 31)
        #expect(harness.provider.calls.count < 10)
    }
}

extension SyncEngineTests.Harness {
    /// Waits until the `count`-th write has failed and its retry waits. The
    /// clock must not move before: the wait starts from the clock's time
    /// when the engine sets it.
    func writeFailed(_ count: Int) async {
        #expect(await eventually { writer.writes.count == count }, "write \(count)")
        #expect(await eventually { await engine.isWaitingToWrite }, "wait after write \(count)")
    }

    /// The same for creates: the `count`-th create has been asked for, and
    /// the next try waits.
    func createFailed(_ count: Int) async {
        #expect(await eventually { writer.creates.count == count }, "create \(count)")
        #expect(await eventually { await engine.isWaitingToWrite }, "wait after create \(count)")
    }

    /// Moves the clock forward, and checks that no write comes of it.
    func advanceQuietlyForWrites(_ seconds: Double) async {
        let count = writer.writes.count
        clock.advance(by: .seconds(seconds))
        await giveWay()
        #expect(writer.writes.count == count, "no write after \(seconds) s")
    }
}
