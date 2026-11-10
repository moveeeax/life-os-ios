import Foundation
import Testing
@testable import LifeOS

@MainActor struct RecordsTests {
    @Test func demoRowsBehindTheLists() {
        let money = MoneyModel(demo: true)
        #expect(Set(money.month.recent.map(\.id)).isSubset(of: Set(money.transactions.keys)))
        let food = FoodModel(demo: true)
        #expect(food.diary["breakfast"]?.count == 3)
        #expect(food.diary["breakfast"]?.last?.grams == nil)
    }

    @Test func freelanceDeleteInDemo() async {
        let m = FreelanceModel(demo: true)
        let first = m.day.entries[0]
        await m.delete(entry: first)
        #expect(!m.day.entries.contains { $0.id == first.id })
    }
}

@MainActor struct OutboxShapeTests {
    /// A food write queued before fat and carbs were sent along still reads.
    @Test func oldFoodEntryDecodes() throws {
        let old = #"{"foodEntry":{"date":"2026-11-09","meal":"snack","name":"Банан","kcal":90,"proteinG":1}}"#
        let e = try JSONDecoder().decode(Effect.self, from: Data(old.utf8))
        guard case let .foodEntry(_, _, _, kcal, _, fat, carbs) = e else { Issue.record("not food"); return }
        #expect(kcal == 90)
        #expect(fat == nil && carbs == nil)
    }

    @Test func waitingFoodAddsFatAndCarbs() {
        var s = FoodModel.Snapshot()
        FoodModel.apply([.foodEntry(date: "d", meal: "snack", name: "Орехи", kcal: 200, proteinG: 5, fatG: 18,
                                    carbsG: 4)], to: &s, date: "d")
        #expect(s.fat == 18)
        #expect(s.carbs == 4)
    }
}
