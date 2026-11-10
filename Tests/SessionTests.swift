import Foundation
import Testing
@testable import LifeOS

@MainActor private final class Counter {
    var n = 0
}

@MainActor struct SessionTests {
    /// Twenty calls that hit 401 at once renew the session once: the server
    /// rotates the refresh token, so a second refresh with it is refused, and
    /// the auth routes allow 10 calls a minute.
    @Test func concurrentRenewalsRunOnce() async throws {
        let flight = SingleFlight()
        let runs = Counter()
        let calls = (0..<20).map { _ in
            Task { @MainActor in
                try await flight.run {
                    runs.n += 1
                    try await Task.sleep(for: .milliseconds(50))
                }
            }
        }
        for call in calls { try await call.value }
        #expect(runs.n == 1)
    }

    /// Once one renewal is over, the next 401 renews again.
    @Test func nextRenewalRunsAgain() async throws {
        let flight = SingleFlight()
        let runs = Counter()
        try await flight.run { runs.n += 1 }
        try await flight.run { runs.n += 1 }
        #expect(runs.n == 2)
    }

    /// Everyone waiting gets the one renewal's failure.
    @Test func failureReachesEveryone() async {
        let flight = SingleFlight()
        struct Boom: Error {}
        async let a: Void = flight.run { try await Task.sleep(for: .milliseconds(30)); throw Boom() }
        async let b: Void = flight.run { }
        var failed = 0
        do { try await a } catch { failed += 1 }
        do { try await b } catch { failed += 1 }
        #expect(failed == 2)
    }

    /// Signing in again with the saved login: only a refused login signs out;
    /// a rate limit or a server failure is "try later".
    @Test func renewFailureWords() {
        #expect(LifeOS.renewFailure(status: 200) == nil)
        #expect(LifeOS.renewFailure(status: 401) == .signedOut)
        #expect(LifeOS.renewFailure(status: 403) == .signedOut)
        #expect(LifeOS.renewFailure(status: 429) == .later)
        #expect(LifeOS.renewFailure(status: 503) == .later)
    }
}
