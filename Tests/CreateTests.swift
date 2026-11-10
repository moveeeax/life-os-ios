import Foundation
import Testing
@testable import LifeOS

@MainActor struct CreateTests {
    @Test func countries() {
        #expect(CountryPicker.all.contains("GE"))
        #expect(CountryPicker.all.allSatisfy { $0.count == 2 })
        #expect(!CountryPicker.all.contains("001"))
        #expect(CountryPicker.name("GE") == "Грузия")
        #expect(CountryPicker.matching("груз") == ["GE"])
        #expect(CountryPicker.matching("kz").contains("KZ"))
    }

    @Test func words() {
        #expect(NewGoalSheet.kinds == ["steps", "number", "count", "binary"])
        #expect(NewGoalSheet.areas.map(NewGoalSheet.areaTitle).count == Set(NewGoalSheet.areas).count)
        let d = Day.calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 9, minute: 5))!
        #expect(NewPlanItemSheet.clock(d) == "09:05")
    }
}
