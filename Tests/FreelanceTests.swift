import Foundation
import Testing
@testable import LifeOS

@MainActor struct FreelanceTests {
    @Test func listsDecode() throws {
        let deals = try Wire.decode([FreelanceDeal].self, from: Data("""
        {"data": [{"id": "d", "client_id": "c", "client_name": "Acme", "title": "Аудит", "stage": "active",
          "value": 2500.00000000, "currency": "USD", "start_date": "2026-10-01", "end_date": null, "note": "",
          "open_tasks": 2, "received": [{"currency": "USD", "amount": 1000.5}],
          "created_at": "x", "updated_at": "x"}]}
        """.utf8))
        #expect(deals.first?.value == 2500)
        #expect(deals.first?.open == true)
        #expect(FreelanceModel.dealNote(deals[0]) == "Acme · 2 500 $ · получено 1 000,50 $ · 2 шага")

        let entries = try Wire.decode([FreelanceEntry].self, from: Data("""
        {"data": [{"id": "e", "kind": "expense", "date": "2026-11-03", "amount": 40, "currency": "EUR",
          "client_id": null, "client_name": null, "deal_id": null, "deal_title": null, "note": "",
          "created_at": "x", "updated_at": "x"}], "total": 1, "limit": 30, "offset": 0}
        """.utf8))
        #expect(entries.first?.waiting == false)
        #expect(FreelanceModel.entryTitle(entries[0]) == "Расход")
        #expect(FreelanceModel.signed(entries[0]) == "\u{2212}40 €")

        let months = try Wire.decode([FreelanceMonth].self, from: Data("""
        {"data": [{"month": "2026-11", "entries": 3, "totals": [
          {"currency": "EUR", "income": 3200, "expense": 0, "net": 3200, "entries": 1},
          {"currency": "USD", "income": 0, "expense": 40, "net": -40, "entries": 2}]}],
         "totals": []}
        """.utf8))
        #expect(months.first?.totals.count == 2)
    }

    @Test func entryLaidOverEveryList() {
        var s = FreelanceModel.demoSnapshot
        let e = Effect.freelanceEntry(tempId: "t", kind: "income", date: "2026-11-09", amount: 1_000, currency: "EUR",
                                     client: "c1", deal: "d2", note: "")
        FreelanceModel.apply([e, e], to: &s)
        #expect(s.entries.first?.id == "t")
        #expect(s.entries.filter { $0.id == "t" }.count == 1)
        #expect(s.entries.first?.clientName == "Nordwind GmbH")
        #expect(s.totals("2026-11").first { $0.currency == "EUR" }?.income == 4_200)
        // Another currency gets its own line: amounts are never added across.
        #expect(s.totals("2026-11").first { $0.currency == "USD" }?.net == -40)
        #expect(s.deals.first { $0.id == "d2" }?.received == [CurrencyAmount(currency: "EUR", amount: 7_400)])
        #expect(s.clients.first { $0.id == "c1" }?.income == [CurrencyAmount(currency: "EUR", amount: 7_400)])
    }

    @Test func entryInANewMonthAndCurrency() {
        var s = FreelanceModel.Snapshot()
        FreelanceModel.apply([.freelanceEntry(tempId: "t", kind: "expense", date: "2026-12-01", amount: 5,
                                            currency: "GBP", client: nil, deal: nil, note: "домен")], to: &s)
        #expect(s.months.map(\.month) == ["2026-12"])
        #expect(s.totals("2026-12") == [FreelanceTotal(currency: "GBP", income: 0, expense: 5, net: -5, entries: 1)])
    }

    @Test func stageMovesTheDealBetweenLists() {
        var s = FreelanceModel.demoSnapshot
        #expect(s.openDeals.map(\.id) == ["d1", "d2"])
        FreelanceModel.apply([.dealStage(id: "d2", stage: "done")], to: &s)
        #expect(s.openDeals.map(\.id) == ["d1"])
        #expect(s.closedDeals.map(\.id) == ["d2", "d3"])
    }

    @Test func stepsOverlay() {
        var list = FreelanceModel.demoSteps["d2"]!
        FreelanceModel.apply([.taskStatus(id: "s2", done: true),
                             .dealStep(deal: "d2", tempId: "n", title: "Созвон"),
                             .dealStep(deal: "d2", tempId: "n", title: "Созвон"),
                             .dealStep(deal: "d1", tempId: "m", title: "чужой")], deal: "d2", to: &list)
        #expect(list.first { $0.id == "s2" }?.done == true)
        #expect(list.filter { $0.id == "n" }.count == 1)
        #expect(!list.contains { $0.id == "m" })
    }

    @Test func words() {
        #expect(FreelanceModel.monthTitle("2026-11") == "Ноябрь")
        #expect(FreelanceModel.stageTitle("negotiation") == "Переговоры")
        #expect(FreelanceModel.parse("1 500,555", currency: "USD") == 1500.56)
        #expect(abs((FreelanceModel.parse("0,0000000123", currency: "BTC") ?? 0) - 0.00000001) < 1e-12)
        #expect(FreelanceModel.parse("0", currency: "USD") == nil)
        #expect(FreelanceModel.amounts([.init(currency: "EUR", amount: 6_400), .init(currency: "USD", amount: 0)])
                == "6 400 €")
        let t = FreelanceTotal(currency: "USD", income: 1_800, expense: 40, net: 1_760, entries: 2)
        #expect(FreelanceModel.net(-40, "USD") == "\u{2212}40 $")
        #expect(FreelanceModel.totalNote(t) == "доход 1 800 $ · расход 40 $")
    }
}
