import Foundation
import Testing
@testable import LifeOS

/// A server for one Link: every call written down, the answer chosen by the
/// test; `during` runs inside a call, before it answers.
@MainActor
final class FakeServer {
    struct Sent { let method: String; let path: String; let headers: [String: String] }

    private(set) var sent: [Sent] = []
    var answer: (String, String) throws -> Data = { _, _ in Data(#"{"data": 1}"#.utf8) }
    var during: () -> Void = {}

    func call(_ m: String, _ path: String, _ q: [String: String], _ body: Data?,
              _ headers: [String: String]) async throws -> Data {
        sent.append(Sent(method: m, path: path, headers: headers))
        during()
        return try answer(m, path)
    }
}

/// A Link of its own: a fake server, the cache and outbox in a fresh
/// temporary folder, the owner in its own defaults, no network watch.
@MainActor func testLink(_ server: FakeServer) -> Link {
    let dir = FileManager.default.temporaryDirectory.appending(path: "link-\(UUID().uuidString)")
    let defaults = UserDefaults(suiteName: "link-\(UUID().uuidString)")!
    return Link(call: server.call, cache: dir.appending(path: "answers.sqlite"), outbox: dir.appending(path: "outbox.json"),
                defaults: defaults, watch: false)
}

/// Lets the outbox's drain run to its end.
@MainActor func drained(_ link: Link) async {
    for _ in 0..<200 where link.outbox.sending { await Task.yield() }
}

private let offline: @Sendable (String, String) throws -> Data = { _, _ in
    throw LifeOS.Failure.transport(URLError(.notConnectedToInternet))
}

@MainActor
struct ShellTests {
    // MARK: The meal of a food row

    @Test func thePlusOfADiaryRowKeepsItsMeal() {
        let shell = Shell(link: testLink(FakeServer()))
        shell.hour = 21
        shell.open(.food, meal: "breakfast")
        #expect(shell.input?.meal.key == "breakfast")
        shell.open(.food)
        #expect(shell.input?.meal.key == "dinner")
        shell.input?.choose(meal: "lunch")
        #expect(shell.input?.meal.key == "lunch")
        shell.input?.choose(meal: "nonsense")
        #expect(shell.input?.meal.key == "lunch")
    }

    // MARK: Reset

    @Test func aLostSessionKeepsTheQueueAndClearsTheScreens() async {
        let server = FakeServer()
        server.answer = offline
        let link = testLink(server)
        let shell = Shell(link: link)
        link.outbox.send(Write("POST", "food/entries", json: ["name": "кофе"]))
        await drained(link)
        let chat = shell.chat
        shell.open(.food)
        shell.afterAni = .measure
        shell.ani = true
        shell.workout = true

        shell.reset(forgetData: false)

        #expect(!shell.signedIn)
        #expect(link.outbox.pending.count == 1)
        #expect(shell.chat !== chat)
        #expect(shell.sheet == nil)
        #expect(shell.input == nil)
        #expect(shell.afterAni == nil)
        #expect(!shell.ani && !shell.workout)
        #expect(shell.cues.isEmpty)
    }

    @Test func signingOutForgetsTheQueue() async {
        let server = FakeServer()
        server.answer = offline
        let link = testLink(server)
        let shell = Shell(link: link)
        link.adopt("a@example.com")
        link.outbox.send(Write("POST", "food/entries", json: ["name": "кофе"]))
        await drained(link)
        shell.reset(forgetData: true)
        #expect(link.outbox.pending.isEmpty)
        #expect(link.owner == nil)
    }

    // MARK: Whose data

    @Test func anotherPersonSigningInForgetsTheQueue() async {
        let server = FakeServer()
        server.answer = offline
        let link = testLink(server)
        link.adopt("A@example.com ")
        link.outbox.send(Write("POST", "food/entries", json: ["name": "кофе"]))
        await drained(link)

        link.adopt("a@example.com")            // the same person: kept
        #expect(link.outbox.pending.count == 1)
        link.adopt("b@example.com")            // another: dropped
        #expect(link.outbox.pending.isEmpty)
        #expect(link.owner == "b@example.com")
    }

    @Test func anUnknownOwnerIsForgotten() {
        #expect(Link.mustForget(owner: nil, signingIn: "a@example.com"))
        #expect(!Link.mustForget(owner: "a@example.com", signingIn: " A@Example.com"))
        #expect(Link.mustForget(owner: "a@example.com", signingIn: "b@example.com"))
    }

    // MARK: Generation

    @Test func anAnswerFromBeforeForgetIsNotCached() async throws {
        let server = FakeServer()
        let link = testLink(server)
        server.during = { link.forget() }
        let first: Int = try await link.get("food/day", ["date": "2026-11-09"])
        #expect(first == 1)
        server.during = {}
        server.answer = offline
        await #expect(throws: LifeOS.Failure.self) {
            let _: Int = try await link.get("food/day", ["date": "2026-11-09"])
        }
    }

    @Test func anAnswerIsCachedOtherwise() async throws {
        let server = FakeServer()
        let link = testLink(server)
        let _: Int = try await link.get("food/day")
        server.answer = offline
        // Asked anyway (as "Повторить" does): the kept answer is the fallback.
        let again: Int = try await link.get("food/day", fresh: true)
        #expect(again == 1)
        #expect(link.offline)
    }

    @Test func aDrainStopsWhenForgotten() async {
        let server = FakeServer()
        let link = testLink(server)
        let next = Write("POST", "money/transactions", json: ["amount": 1])
        server.during = {
            guard server.sent.count == 1 else { return }
            link.forget()
            link.outbox.send(next)             // the next person's write
        }
        link.outbox.send(Write("POST", "food/entries", json: ["name": "кофе"]))
        await drained(link)
        #expect(link.outbox.pending.map(\.id) == [next.id])
        #expect(server.sent.count == 1)
    }

    // MARK: Outbox

    @Test func everyWriteCarriesItsKey() async {
        let server = FakeServer()
        let link = testLink(server)
        let write = Write("PUT", "workout/sets/s1", json: ["reps": 8])
        link.outbox.send(write)
        await drained(link)
        #expect(server.sent.first?.headers["Idempotency-Key"] == write.id.uuidString)
        #expect(link.outbox.pending.isEmpty)
    }

    @Test func aRefusedWriteIsSaidUntilTheNextOneGoes() async {
        let server = FakeServer()
        let link = testLink(server)
        server.answer = { _, _ in
            throw LifeOS.Failure.api(status: 400, code: "invalid_body", message: "Нет такого счета")
        }
        link.outbox.send(Write("POST", "money/transactions", json: ["amount": 1]))
        await drained(link)
        #expect(link.outbox.refused == "Нет такого счета")
        #expect(link.outbox.pending.isEmpty)
        let shell = Shell(link: link)
        #expect(shell.refused == "Нет такого счета")

        server.answer = { _, _ in Data(#"{"data": {"id": "x"}}"#.utf8) }
        link.outbox.send(Write("POST", "food/entries", json: ["name": "кофе"]))
        await drained(link)
        #expect(link.outbox.refused == nil)
    }

    @Test func aTapClearsTheRefusal() async {
        let server = FakeServer()
        let link = testLink(server)
        server.answer = { _, _ in throw LifeOS.Failure.api(status: 404, code: "not_found", message: "") }
        link.outbox.send(Write("DELETE", "tasks/items/k1"))
        await drained(link)
        #expect(link.outbox.refused == "not_found")
        Shell(link: link).dismissRefused()
        #expect(link.outbox.refused == nil)
    }

    @Test func aKeyInProgressWaits() async {
        let server = FakeServer()
        let link = testLink(server)
        server.answer = { _, _ in
            throw LifeOS.Failure.api(status: 409, code: "idempotency_key_in_progress", message: "")
        }
        link.outbox.send(Write("POST", "habits/h1/add", json: ["value": 250]))
        await drained(link)
        #expect(link.outbox.pending.count == 1)
        #expect(link.outbox.refused == nil)
    }
}
