import Foundation
import Testing
@testable import TodoCore

@Suite("RunningCopy")
struct RunningCopyTests {
    private let morning = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var later: Date { morning.addingTimeInterval(5) }

    @Test("Alone, or listed alone, a copy stays")
    func alone() {
        let me = RunningCopy(processID: 500, launchDate: morning)
        #expect(!me.mustQuit(seeing: []))
        #expect(!me.mustQuit(seeing: [me]))
    }

    @Test("A copy quits when another one started before it")
    func quitsForAnOlderCopy() {
        let older = RunningCopy(processID: 900, launchDate: morning)
        let me = RunningCopy(processID: 100, launchDate: later)
        // The process ID does not matter when the dates differ.
        #expect(me.mustQuit(seeing: [me, older]))
        #expect(!older.mustQuit(seeing: [older, me]))
    }

    @Test("Several copies: only the first one stays")
    func severalCopies() {
        let copies = [
            RunningCopy(processID: 300, launchDate: later),
            RunningCopy(processID: 200, launchDate: morning),
            RunningCopy(processID: 400, launchDate: later.addingTimeInterval(1)),
        ]
        let staying = copies.filter { !$0.mustQuit(seeing: copies) }
        #expect(staying.map(\.processID) == [200])
    }

    @Test("With the same launch date, the lower process ID stays")
    func sameDate() {
        let first = RunningCopy(processID: 100, launchDate: morning)
        let second = RunningCopy(processID: 101, launchDate: morning)
        #expect(!first.mustQuit(seeing: [first, second]))
        #expect(second.mustQuit(seeing: [first, second]))
    }

    @Test("With a launch date missing, the lower process ID stays", arguments: [
        (Date?.none, Date?.none),
        (Date?.none, Date?(Date(timeIntervalSinceReferenceDate: 0))),
        (Date?(Date(timeIntervalSinceReferenceDate: 0)), Date?.none),
    ])
    func missingDate(dates: (Date?, Date?)) {
        let first = RunningCopy(processID: 100, launchDate: dates.0)
        let second = RunningCopy(processID: 101, launchDate: dates.1)
        #expect(!first.mustQuit(seeing: [first, second]))
        #expect(second.mustQuit(seeing: [first, second]))
    }

    @Test("Of two copies that see each other, exactly one quits")
    func exactlyOneQuits() {
        let dates: [Date?] = [nil, morning, later]
        for firstDate in dates {
            for secondDate in dates {
                for (firstID, secondID) in [(Int32(100), Int32(101)), (101, 100)] {
                    let first = RunningCopy(processID: firstID, launchDate: firstDate)
                    let second = RunningCopy(processID: secondID, launchDate: secondDate)
                    let both = [first, second]
                    #expect(first.mustQuit(seeing: both) != second.mustQuit(seeing: both))
                }
            }
        }
    }
}
