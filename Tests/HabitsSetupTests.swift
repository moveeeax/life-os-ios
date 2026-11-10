import Foundation
import Testing
@testable import LifeOS

@MainActor struct HabitsSetupTests {
    @Test func decodeAndWords() throws {
        let list = try Wire.decode([HabitItem].self, from: Data("""
        {"data": [{"id": "h", "name": "Шаги", "schedule": "daily", "per_week": null, "goal": 8000, "unit": "",
          "source": "fitness:steps", "direction": "at_least", "target": null, "position": 0,
          "archived_at": null, "created_at": "x"}]}
        """.utf8))
        let s = try Wire.decode([MetricSeries].self, from: Data("""
        {"data": [{"id": "fitness:steps", "module": "fitness", "label": "Steps", "unit": "steps", "reduce": "sum",
          "presence": false, "available": true, "why": null}]}
        """.utf8))
        #expect(HabitsSetup.note(list[0], series: s) == "каждый день · Шаги: от " + Num.trim(8000))
    }

    @Test func notes() {
        let h = HabitsSetup.demoHabits
        #expect(HabitsSetup.note(h[0], series: []) == "каждый день · " + Num.trim(2000) + " мл")
        #expect(HabitsSetup.note(h[2], series: []) == "3 раза в неделю")
        #expect(HabitsSetup.seriesTitle(.init(id: "x:y", label: "Other", unit: "", presence: true, available: true))
                == "Other")
    }
}

@MainActor struct StepsGoalTests {
    @Test func fromTheStepsHabit() {
        #expect(BodyModel.stepsGoal(HabitsSetup.demoHabits) == 10_000)
        let none = HabitsSetup.demoHabits.filter { $0.source == "manual" }
        #expect(BodyModel.stepsGoal(none) == nil)
    }
}
