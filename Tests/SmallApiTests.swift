import Foundation
import Testing
@testable import LifeOS

@MainActor struct SmallApiTests {
    @Test func githubCodesWordedHere() throws {
        let r = GithubModel.demoRepos[0]
        let items = try Wire.decode([GithubRepo.Item].self, from: Data("""
        {"data": [{"rule": "checks", "detail": "checks fail on main", "code": "failing_checks", "branch": "dev"},
                  {"rule": "issues", "detail": "5 open issues", "code": "open_issues", "count": 5},
                  {"rule": "hygiene", "detail": "x", "code": "missing_basics", "missing": ["license", "readme"]},
                  {"rule": "stale", "detail": "x", "code": "no_recent_push", "months": 14},
                  {"rule": "prs", "detail": "1 open pull request"}]}
        """.utf8))
        #expect(GithubModel.detail(items[0], r) == "падают на dev")
        #expect(GithubModel.detail(items[1], r) == "5 открытых issues")
        #expect(GithubModel.detail(items[2], r) == "нет лицензии, README")
        #expect(GithubModel.detail(items[3], r) == "14 месяцев без пушей: в архив?")
        #expect(GithubModel.detail(items[4], r) == GithubModel.detail("prs", r))
    }

    @Test func russianSeriesAndStepsGoal() throws {
        let s = try Wire.decode([MetricSeries].self, from: Data("""
        {"data": [{"id": "money:expense:KZT", "module": "money", "label": "Expenses, KZT", "label_ru": "Расходы, KZT",
                   "unit": "KZT", "reduce": "sum", "presence": false, "available": true, "why": null},
                  {"id": "fitness:steps", "module": "fitness", "label": "Steps", "unit": "", "reduce": "sum",
                   "presence": false, "available": true, "why": null}]}
        """.utf8))
        #expect(HabitsSetup.seriesTitle(s[0]) == "Расходы, KZT")
        #expect(HabitsSetup.seriesTitle(s[1]) == "Шаги")
        let g = try Wire.decode(FitnessGoals.self, from: Data(#"{"data": {"steps": 12000, "steps_set": true}}"#.utf8))
        #expect(g.stepsSet && g.steps == 12000)
        #expect(BodyModel.stepsTarget(own: 12000, habit: 10000) == 12000)
        #expect(BodyModel.stepsTarget(own: nil, habit: 10000) == 10000)
        #expect(BodyModel.stepsTarget(own: nil, habit: nil) == 8000)
    }
}

struct PlanSourceTests {
    /// GET food/plan answers {data, date, source}: read whole, not unwrapped.
    @Test func planDayWhole() throws {
        let json = #"{"data":[{"time":"08:30","title":"Овсянка","kcal":540,"meal":"breakfast","eaten":true}],"date":"2026-11-11","source":"day"}"#
        let d = try Wire.decode(FoodPlanDay.self, from: Data(json.utf8))
        #expect(d.source == "day")
        #expect(d.data.first?.eaten == true)
        #expect(d.data.first?.proteinG == nil)
    }

    @Test func stepsGoalTyped() {
        #expect(BodyModel.stepsGoal(typed: "10 000") == 10_000)
        #expect(BodyModel.stepsGoal(typed: "500") == nil)
        #expect(BodyModel.stepsGoal(typed: "") == nil)
    }
}
