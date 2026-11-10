import Foundation
import Testing
@testable import LifeOS

@MainActor struct OutboxSeenTests {
    /// A write the server applied while its answer is still on the way is
    /// not laid over the screen again; a server without the route changes nothing.
    @Test func appliedWritesLeaveTheOverlay() async {
        let server = FakeServer()
        let link = testLink(server)
        let water = Write("POST", "food/water", json: ["date": "2026-11-10", "add_ml": 250],
                          effect: .water(date: "2026-11-10", ml: 250))
        let food = Write("POST", "food/entries", json: [:],
                         effect: .foodEntry(date: "2026-11-10", meal: "lunch", name: "Суп", kcal: 300, proteinG: 10))
        server.answer = { m, path in
            if path == "idempotency/seen" { return Data(#"{"data": ["\#(water.id.uuidString)"]}"#.utf8) }
            throw LifeOS.Failure.transport(URLError(.notConnectedToInternet))
        }
        link.outbox.send(water)
        link.outbox.send(food)
        await drained(link)
        #expect(link.outbox.effects.count == 2)
        await link.outbox.checkApplied()
        #expect(link.outbox.effects == [food.effect!])

        server.answer = { _, path in
            if path == "idempotency/seen" { throw LifeOS.Failure.api(status: 404, code: "not_found", message: "") }
            throw LifeOS.Failure.transport(URLError(.notConnectedToInternet))
        }
        await link.outbox.checkApplied()
        #expect(link.outbox.effects == [food.effect!])
        link.outbox.clear()
        await link.outbox.checkApplied()
        #expect(link.outbox.effects.isEmpty)
    }
}
