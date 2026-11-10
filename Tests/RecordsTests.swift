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
