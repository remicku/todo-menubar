import Foundation
import Testing
@testable import TodoCore

@Suite("Fallback policy")
struct FallbackPolicyTests {
    /// 08:00 UTC on November 15, 2026.
    static let start = Date(timeIntervalSince1970: 1_794_729_600)

    static func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    @Test("A new policy reads My Day")
    func startsWithMyDay() {
        let policy = FallbackPolicy()
        #expect(policy.read(at: Self.start) == .myDay)
        #expect(!policy.isFallingBack)
    }

    @Test("Three structural failures in a row switch, the third says so; two do not")
    func threeStructuralFailures() {
        var policy = FallbackPolicy()

        let first = policy.myDayFailed(.structural, at: Self.at(0))
        #expect(!first)
        let second = policy.myDayFailed(.structural, at: Self.at(2))
        #expect(!second)
        #expect(policy.read(at: Self.at(7)) == .myDay)
        let third = policy.myDayFailed(.structural, at: Self.at(7))
        #expect(third)

        #expect(policy.isFallingBack)
        #expect(policy.read(at: Self.at(7)) == .official)
        // Further failures, if any, switch nothing more.
        let fourth = policy.myDayFailed(.structural, at: Self.at(8))
        #expect(!fourth)
    }

    @Test("Failures a retry may fix, or that need a sign-in, or that are no failure, never count", arguments: [
        RetryPolicy.FailureKind.transient(retryAfter: nil),
        .transient(retryAfter: .seconds(30)),
        .auth,
        .cancelled,
    ])
    func otherKindsNeverCount(kind: RetryPolicy.FailureKind) {
        var policy = FallbackPolicy()

        for second in 0..<10 {
            let switched = policy.myDayFailed(kind, at: Self.at(Double(second)))
            #expect(!switched)
        }

        #expect(policy.failuresInARow == 0)
        #expect(policy.read(at: Self.at(10)) == .myDay)
    }

    @Test("A failure that does not count does not break the run either")
    func otherKindsDoNotReset() {
        var policy = FallbackPolicy()

        _ = policy.myDayFailed(.structural, at: Self.at(0))
        _ = policy.myDayFailed(.transient(retryAfter: nil), at: Self.at(2))
        _ = policy.myDayFailed(.structural, at: Self.at(7))
        _ = policy.myDayFailed(.auth, at: Self.at(22))

        let third = policy.myDayFailed(.structural, at: Self.at(82))
        #expect(third)
    }

    @Test("A read of the feed that works starts the count again")
    func successResets() {
        var policy = FallbackPolicy()
        _ = policy.myDayFailed(.structural, at: Self.at(0))
        _ = policy.myDayFailed(.structural, at: Self.at(2))

        policy.myDayWorked()

        #expect(policy.failuresInARow == 0)
        let first = policy.myDayFailed(.structural, at: Self.at(70))
        #expect(!first)
        let second = policy.myDayFailed(.structural, at: Self.at(72))
        #expect(!second)
        let third = policy.myDayFailed(.structural, at: Self.at(77))
        #expect(third)
    }

    /// A policy that switched at `at(0)`.
    private func switched() -> FallbackPolicy {
        var policy = FallbackPolicy()
        for second in [-7.0, -5, 0] {
            _ = policy.myDayFailed(.structural, at: Self.at(second))
        }
        return policy
    }

    @Test("The feed is tried again 30 minutes after the switch, not a second before")
    func probeAfterThirtyMinutes() {
        let policy = switched()

        #expect(policy.read(at: Self.at(30 * 60 - 1)) == .official)
        #expect(policy.read(at: Self.at(30 * 60)) == .probe)
        #expect(policy.read(at: Self.at(5 * 60 * 60)) == .probe)
    }

    @Test("A try that fails waits another 30 minutes, whatever the failure")
    func failedProbe() {
        for kind in [RetryPolicy.FailureKind.structural, .transient(retryAfter: nil), .auth] {
            var policy = switched()

            let switched = policy.myDayFailed(kind, at: Self.at(1800))
            #expect(!switched)

            #expect(policy.isFallingBack)
            #expect(policy.read(at: Self.at(1800 + 1799)) == .official)
            #expect(policy.read(at: Self.at(3600)) == .probe)
        }
    }

    @Test("A try that works brings My Day back, with a new count")
    func probeWorks() {
        var policy = switched()

        policy.myDayWorked()

        #expect(!policy.isFallingBack)
        #expect(policy.read(at: Self.at(1801)) == .myDay)
        let switched = policy.myDayFailed(.structural, at: Self.at(1900))
        #expect(!switched)
    }

    @Test("A clock set back does not put the next try off")
    func clockSetBack() {
        let policy = switched()

        #expect(policy.read(at: Self.at(-3600)) == .probe)
    }
}
