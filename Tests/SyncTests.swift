import Foundation
import Testing
@testable import LifeOS

struct SyncTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// A glance away keeps the kept answers; a minute away asks everything again.
    @Test func returnAfterAMinute() {
        #expect(!Shell.staleOnReturn(awayAt: nil, now: t0))
        #expect(!Shell.staleOnReturn(awayAt: t0, now: t0.addingTimeInterval(20)))
        #expect(Shell.staleOnReturn(awayAt: t0, now: t0.addingTimeInterval(60)))
        #expect(Shell.staleOnReturn(awayAt: t0, now: t0.addingTimeInterval(3600)))
    }

    /// The timer (once a minute) loads the screens every second turn.
    @Test func tickEveryTwoMinutes() {
        #expect(Shell.due(synced: nil, now: t0))
        #expect(!Shell.due(synced: t0, now: t0.addingTimeInterval(60)))
        #expect(Shell.due(synced: t0, now: t0.addingTimeInterval(120)))
        // A minute's sleep wakes a little early or late: 119.5 s still counts.
        #expect(Shell.due(synced: t0, now: t0.addingTimeInterval(119.5)))
    }

    /// A diary write marks the plan old: its rows are ticked from the diary.
    @Test func diaryTouchesPlan() {
        #expect(Freshness.touched(by: "food/entries")?.contains("food/plan") == true)
        #expect(Freshness.touched(by: "food/plan")?.contains("food/plan") == true)
    }
}
