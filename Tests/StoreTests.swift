import Foundation
import Testing
@testable import LifeOS

/// A Link whose clock the test moves.
@MainActor final class Clock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
}

@MainActor func clockedLink(_ server: FakeServer, _ clock: Clock) -> Link {
    let dir = FileManager.default.temporaryDirectory.appending(path: "store-\(UUID().uuidString)")
    let defaults = UserDefaults(suiteName: "store-\(UUID().uuidString)")!
    return Link(call: server.call, cache: dir.appending(path: "answers.sqlite"),
                outbox: dir.appending(path: "outbox.json"), defaults: defaults, watch: false,
                now: { clock.now })
}

private let day = Data(#"{"data": 7}"#.utf8)

@MainActor
struct StoreTests {
    @Test func keepsAnswersAndMarksThemOld() {
        let file = FileManager.default.temporaryDirectory.appending(path: "s-\(UUID().uuidString).sqlite")
        let store = AnswerStore(file: file)
        store.put(day, key: "food/day?date=1", path: "food/day", at: Date(timeIntervalSince1970: 100))
        store.put(day, key: "money/accounts?", path: "money/accounts", at: Date(timeIntervalSince1970: 100))
        #expect(store.get("food/day?date=1")?.body == day)
        #expect(store.get("food/day?date=1")?.at == Date(timeIntervalSince1970: 100))

        store.stale(["food"])
        #expect(store.get("food/day?date=1")?.at == Date(timeIntervalSince1970: 0))
        #expect(store.get("money/accounts?")?.at == Date(timeIntervalSince1970: 100))
        #expect(store.count == 2)

        // A second store on the same file sees the same answers.
        #expect(AnswerStore(file: file).get("money/accounts?")?.body == day)
        store.clear()
        #expect(store.count == 0)
    }

    @Test func aFreshAnswerDoesNotAskTheServer() async throws {
        let server = FakeServer()
        server.answer = { _, _ in day }
        let clock = Clock()
        let link = clockedLink(server, clock)

        let a: Int = try await link.get("food/day", ["date": "2026-11-09"])
        let b: Int = try await link.get("food/day", ["date": "2026-11-09"])
        #expect(a == 7 && b == 7)
        #expect(server.sent.count == 1)

        clock.now += 119
        let _: Int = try await link.get("food/day", ["date": "2026-11-09"])
        #expect(server.sent.count == 1)

        clock.now += 2  // past two minutes
        let _: Int = try await link.get("food/day", ["date": "2026-11-09"])
        #expect(server.sent.count == 2)
    }

    @Test func freshAsksAnyway() async throws {
        let server = FakeServer()
        server.answer = { _, _ in day }
        let link = clockedLink(server, Clock())
        let _: Int = try await link.get("money/accounts")
        let _: Int = try await link.get("money/accounts", fresh: true)
        #expect(server.sent.count == 2)
    }

    @Test func aTakenWriteMakesItsAnswersOld() async throws {
        let server = FakeServer()
        server.answer = { _, _ in day }
        let link = clockedLink(server, Clock())
        let _: Int = try await link.get("food/day", ["date": "d"])
        let _: Int = try await link.get("money/accounts")

        link.outbox.send(Write("POST", "food/water", json: ["date": "d", "add_ml": 250]))
        await drained(link)

        let _: Int = try await link.get("food/day", ["date": "d"])
        let _: Int = try await link.get("money/accounts")
        let reads = server.sent.filter { $0.method == "GET" }.map(\.path)
        #expect(reads == ["food/day", "money/accounts", "food/day"])
    }

    @Test func aniActionsMakeEverythingOld() async throws {
        let server = FakeServer()
        server.answer = { _, _ in day }
        let link = clockedLink(server, Clock())
        let _: Int = try await link.get("money/accounts")
        link.touched("ani/actions/1/confirm")
        let _: Int = try await link.get("money/accounts")
        #expect(server.sent.count == 2)
    }

    @Test func readsOnTheWayAreShared() async throws {
        let server = FakeServer()
        server.answer = { _, _ in day }
        let link = clockedLink(server, Clock())
        async let a: Int = link.get("today", ["date": "d"])
        async let b: Int = link.get("today", ["date": "d"])
        let (x, y) = try await (a, b)
        #expect(x == 7 && y == 7)
        #expect(server.sent.count == 1)
    }

    @Test func withoutNetworkAnOldAnswerComesBack() async throws {
        let server = FakeServer()
        server.answer = { _, _ in day }
        let clock = Clock()
        let link = clockedLink(server, clock)
        let _: Int = try await link.get("food/day")

        clock.now += 24 * 3600
        server.answer = { _, _ in throw LifeOS.Failure.transport(URLError(.notConnectedToInternet)) }
        let v: Int = try await link.get("food/day")
        #expect(v == 7)
        #expect(link.offline)
    }

    @Test func forgetDropsTheAnswers() async throws {
        let server = FakeServer()
        server.answer = { _, _ in day }
        let link = clockedLink(server, Clock())
        let _: Int = try await link.get("food/day")
        link.forget()
        let _: Int = try await link.get("food/day")
        #expect(server.sent.count == 2)
    }

    @Test func freshnessByPath() {
        #expect(Freshness.maxAge("food/day") == 120)
        #expect(Freshness.maxAge("now/weather") == 1800)
        #expect(Freshness.maxAge("money/categories") == 3600)
        #expect(Freshness.maxAge("fitness/sleep") == 900)
        #expect(Freshness.maxAge("fitness/measurements") == 120)
        #expect(Freshness.touched(by: "habits/h1/checks/2026-11-09") == ["habits", "today"])
        #expect(Freshness.touched(by: "fitness/measurements") == ["fitness/measurements"])
        #expect(Freshness.touched(by: "ani/actions/1/confirm") == nil)
        #expect(Freshness.touched(by: "ani/messages") == [])
        #expect(Freshness.touched(by: "food/water") == ["food/day", "food/week", "food/water", "food/plan", "today", "now/day"])
        #expect(Freshness.touched(by: "food/entries/batch")?.contains("food/recent") == true)
    }
}
