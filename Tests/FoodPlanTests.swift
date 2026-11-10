import Foundation
import Testing
@testable import LifeOS

@MainActor struct FoodPlanTests {
    @Test func dayAndTemplatesDecode() throws {
        let rows = try Wire.decode([FoodPlanRow].self, from: Data("""
        {"data": [{"time": "08:30", "title": "Овсянка", "kcal": 540, "protein_g": 32, "meal": "breakfast", "eaten": true},
                  {"time": "16:30", "title": "Творог", "kcal": 320, "meal": "snack", "eaten": false}],
         "date": "2026-11-10", "source": "template"}
        """.utf8))
        #expect(rows.count == 2 && rows[1].proteinG == nil && rows[0].eaten == true)
        let week = try Wire.decode([FoodPlanTemplate].self, from: Data("""
        {"data": [{"weekday": 1, "meals": [{"time": "08:30", "title": "Овсянка", "kcal": 540, "meal": "breakfast"}]},
                  {"weekday": 2, "meals": []}]}
        """.utf8))
        #expect(week[0].meals.first?.eaten == nil)
        #expect(FoodPlanModel.kcal(rows) == 860)
        #expect(FoodPlanModel.protein(rows) == 32)
    }

    @Test func timesAndWeekdays() {
        #expect(FoodPlanModel.time("8:30") == "08:30")
        #expect(FoodPlanModel.time("830") == "08:30")
        #expect(FoodPlanModel.time("19.05") == "19:05")
        #expect(FoodPlanModel.time("8") == "08:00")
        #expect(FoodPlanModel.time("25:00") == nil)
        #expect(FoodPlanModel.time("") == "00:00" || FoodPlanModel.time("") == nil)
        #expect(FoodPlanModel.clock("08:30") == "8:30")
        #expect(FoodPlanModel.weekday("2026-11-09") == 1)  // a Monday
        #expect(FoodPlanModel.weekday("2026-11-15") == 7)
    }

    @Test func sheetRows() {
        var a = PlanSheet.Line(time: "13:00", title: " Курица ", kcal: "680", protein: "48", meal: 1)
        let b = PlanSheet.Line(time: "8:30", title: "Овсянка", kcal: "540,5", protein: "", meal: 0)
        let rows = PlanSheet.rows([a, b])
        #expect(rows.map(\.time) == ["08:30", "13:00"])
        #expect(rows[1].title == "Курица" && rows[1].meal == "lunch" && rows[1].proteinG == 48)
        #expect(rows[0].kcal == 540.5 && rows[0].proteinG == nil)
        #expect(PlanSheet.problem([a, b]) == nil)
        a.time = "утром"
        #expect(PlanSheet.problem([a]) == "Время пишется как 8:30.")
        let json = rows[0].json
        #expect(json["protein_g"] == nil && json["meal"] as? String == "breakfast")
    }
}
