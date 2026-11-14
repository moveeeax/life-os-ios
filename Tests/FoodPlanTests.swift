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

struct PlanAfterWriteTests {
    let eatenBreakfast = FoodPlanRow(time: "08:00", title: "Каша", kcal: 400, proteinG: nil, meal: "breakfast", eaten: true)
    let lunch = FoodPlanRow(time: "13:00", title: "Суп", kcal: 500, proteinG: 20, meal: "lunch", eaten: nil)
    let eggs = FoodPlanRow(time: "08:30", title: "Яйца", kcal: 300, proteinG: 25, meal: "breakfast", eaten: nil)

    /// 2026-11-11 is a Wednesday (3). The day's own plan replaces its rows,
    /// keeps the diary's ticks and leaves the templates alone.
    @Test func ownDaySave() {
        let d = FoodPlanModel.afterSave([lunch, eggs], weekday: nil, date: "2026-11-11", rows: [eatenBreakfast],
                                        source: "template", week: [])
        #expect(d.source == "day")
        #expect(d.rows.map(\.title) == ["Яйца", "Суп"])
        #expect(d.rows.first?.eaten == true)
        #expect(d.week.isEmpty)
    }

    /// The day's weekday template: it is the day's plan too, unless the day has its own.
    @Test func templateSave() {
        let t = FoodPlanModel.afterSave([eggs], weekday: 3, date: "2026-11-11", rows: [], source: "none", week: [])
        #expect(t.source == "template")
        #expect(t.rows == [eggs])
        #expect(t.week.map(\.weekday) == [3])

        let own = FoodPlanModel.afterSave([eggs], weekday: 3, date: "2026-11-11", rows: [lunch], source: "day", week: [])
        #expect(own.source == "day")
        #expect(own.rows == [lunch])

        let other = FoodPlanModel.afterSave([eggs], weekday: 5, date: "2026-11-11", rows: [lunch], source: "template",
                                            week: [])
        #expect(other.rows == [lunch])
        #expect(other.source == "template")
    }

    @Test func aTemplateWriteAnswersWithTheDayOnANewerServer() {
        let old = Data(#"{"data":{"weekday":3,"meals":[]}}"#.utf8)
        #expect(FoodPlanModel.dayWritten(old) == nil)
        let new = Data("""
        {"data":{"weekday":3,"meals":[]},"day":{"date":"2026-11-11","source":"template","data":[
        {"time":"08:30","title":"Oats","kcal":540,"protein_g":30,"meal":"breakfast","eaten":true}]}}
        """.utf8)
        let day = FoodPlanModel.dayWritten(new)
        #expect(day?.source == "template")
        #expect(day?.data.first?.eaten == true)
        #expect(day?.data.first?.meal == "breakfast")
    }
}
