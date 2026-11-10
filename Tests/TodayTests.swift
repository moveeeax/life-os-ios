import Foundation
import Testing
@testable import LifeOS

// GET today, food/week, fitness/summary, habits/days and auth/me as
// life-os-cpp/docs/openapi.yaml gives them.

/// Three tasks today and one late, two habits of four, a goal at 64%, a trip
/// in 18 days, five in the inbox.
private let fixtureDigest = Data("""
{"data": {
  "focus": null,
  "errors": [],
  "tasks": {
    "late_count": 1,
    "first_late": {"id": "t0", "title": "Налоги", "due": "2026-11-05"},
    "today": [
      {"id": "t1", "title": "Отправить счет", "status": "open"},
      {"id": "t2", "title": "Позвонить", "status": "in_progress"},
      {"id": "t3", "title": "Купить хлеб", "status": "open"},
      {"id": "t4", "title": "Почта", "status": "done"}
    ],
    "inbox_count": 5,
    "late": [{"id": "t0", "title": "Налоги", "due": "2026-11-05"}]
  },
  "habits": {"done": 2, "total": 4, "left": ["Чтение", "Вода"], "week": []},
  "goals": [
    {"id": "g1", "title": "AWS SAA", "kind": "steps", "due": "2026-12-31", "pace": "on_track",
     "progress": 0.64, "days_left": 52, "unit": "", "detail": {}},
    {"id": "g2", "title": "Марафон", "kind": "binary", "due": "2027-05-01", "pace": "behind",
     "progress": null, "days_left": 173, "unit": "", "detail": {}}
  ],
  "travel": {
    "next_trip": {"id": "r1", "name": "Тбилиси", "start_date": "2026-11-27", "days_to": 18},
    "near": []
  }
}}
""".utf8)

/// Monday 2 November to Sunday 8 November: three days with entries.
private let foodWeek = try! Wire.decode(FoodWeek.self, from: Data("""
{"data": {
  "from": "2026-11-02",
  "days": [
    {"date": "2026-11-02", "kcal": 1800, "protein_g": 100, "fat_g": 60, "carbs_g": 200, "entries": 4},
    {"date": "2026-11-03", "kcal": 0, "protein_g": 0, "fat_g": 0, "carbs_g": 0, "entries": 0},
    {"date": "2026-11-04", "kcal": 2200, "protein_g": 120, "fat_g": 70, "carbs_g": 230, "entries": 5},
    {"date": "2026-11-05", "kcal": 2000, "protein_g": 110, "fat_g": 65, "carbs_g": 210, "entries": 3},
    {"date": "2026-11-06", "kcal": 0, "protein_g": 0, "fat_g": 0, "carbs_g": 0, "entries": 0},
    {"date": "2026-11-07", "kcal": 0, "protein_g": 0, "fat_g": 0, "carbs_g": 0, "entries": 0},
    {"date": "2026-11-08", "kcal": 0, "protein_g": 0, "fat_g": 0, "carbs_g": 0, "entries": 0}
  ],
  "targets": {"kcal": 2000, "protein_g": 120, "fat_g": 70, "carbs_g": 220}
}}
""".utf8))

/// Two nights of sleep, one day without.
private let summaries = try! Wire.decode([FitnessSummary].self, from: Data("""
{"data": [
  {"date": "2026-11-02", "steps": 8000, "sleep_duration_minutes": 420, "resting_bpm": 58},
  {"date": "2026-11-03", "steps": 6000, "sleep_duration_minutes": null, "resting_bpm": null},
  {"date": "2026-11-04", "steps": 9000, "sleep_duration_minutes": 440, "resting_bpm": 57}
], "count": 3, "total": 3}
""".utf8))

/// A daily habit done three days of seven, a weekly one twice of three.
private let habitWeek = try! Wire.decode([HabitDays].self, from: Data("""
{"data": [
  {"id": "h1", "name": "Растяжка", "schedule": "daily", "per_week": null, "unit": "", "source": "manual",
   "target": null, "week_done": null, "no_data": false, "days": [
    {"date": "2026-11-02", "done": true, "manual": true, "value": null},
    {"date": "2026-11-03", "done": false, "manual": false, "value": null},
    {"date": "2026-11-04", "done": true, "manual": true, "value": null},
    {"date": "2026-11-05", "done": true, "manual": true, "value": null}
  ]},
  {"id": "h2", "name": "Бассейн", "schedule": "weekly", "per_week": 3, "unit": "", "source": "manual",
   "target": null, "week_done": 2, "no_data": false, "days": []}
]}
""".utf8))

private let report = try! Wire.decode(MoneyReport.self, from: Data("""
{"data": {"blocks": [
  {"currency": "KZT", "income": 0, "expense": 64000, "median3_expense": 196000, "categories": []},
  {"currency": "USD", "income": 0, "expense": 12, "median3_expense": null, "categories": []}
]}}
""".utf8))

@MainActor struct TodayTests {
    @Test func sectionsFromDigest() {
        let d = try! Wire.decode(TodayDigest.self, from: fixtureDigest)
        let s = TodayModel.sections(d)
        #expect(s.map(\.title) == ["Задачи", "Цели", "Проекты", "Учеба", "GitHub", "Поездки", "Freelance", "Медархив", "Заметки"])
        #expect(s.map(\.place) == [.tasks, .goals, .projects, .learning, .github, .travel, .freelance, .medical, .notes])
        #expect(s[0].note == "3 на сегодня, 1 просрочена, входящих 5")
        #expect(s[1].note == "AWS SAA: 64%")
        #expect(s[5].note == "Тбилиси через 18 дней")
        #expect(s.filter { $0.note.isEmpty }.map(\.place) == [.projects, .learning, .github, .freelance, .medical, .notes])
    }

    @Test func sectionsWithoutModules() {
        let d = try! Wire.decode(TodayDigest.self, from: "{\"data\":{\"focus\":null,\"errors\":[]}}".data(using: .utf8)!)
        #expect(TodayModel.sections(d).map(\.title) == ["Задачи", "Цели", "Проекты", "Учеба", "GitHub", "Поездки", "Freelance", "Медархив", "Заметки"])
        #expect(TodayModel.sections(d).allSatisfy { $0.note == "" })
    }

    @Test func sectionsWithoutLateOrInbox() {
        let d = try! Wire.decode(TodayDigest.self, from: Data("""
        {"data": {"focus": null, "errors": [],
          "tasks": {"late_count": 0, "first_late": null, "today": [], "inbox_count": 0},
          "travel": {"next_trip": null, "near": []},
          "goals": []}}
        """.utf8))
        let s = TodayModel.sections(d)
        #expect(s[0].note == "0 на сегодня")
        #expect(s[1].note == "")
        #expect(s[2].note == "")
    }

    @Test func menuOnlyFromToday() {
        let d = try! Wire.decode(TodayDigest.self, from: fixtureDigest)
        let before = TodayModel.sections(nil)
        #expect(TodayModel.menu(d, offset: 0, previous: before) == TodayModel.sections(d))
        #expect(TodayModel.menu(d, offset: 1, previous: before) == before)
        #expect(TodayModel.menu(d, offset: -1, previous: before) == before)
        #expect(TodayModel.menu(nil, offset: 0, previous: TodayModel.sections(d)) == TodayModel.sections(d))
    }

    @Test func weekAverages() {
        let w = TodayModel.week(foodWeek, nil, summaries, nil)   // 3 дня с записями: 1800, 2200, 2000; сон 420 и 440
        #expect(w.kcalPerDay == 2000)
        #expect(w.proteinPerDay == 110)
        #expect(w.kcalTarget == 2000)
        #expect(w.proteinTarget == 120)
        #expect(w.sleepAvgMinutes == 430)
        #expect(w.spent.isEmpty)
        #expect(w.habits.isEmpty)
    }

    @Test func weekWithoutData() {
        let w = TodayModel.week(nil, nil, nil, nil)
        #expect(w.kcalPerDay == nil)
        #expect(w.sleepAvgMinutes == nil)
    }

    @Test func weekSpentPerCurrency() {
        let w = TodayModel.week(nil, report, nil, nil)
        #expect(w.spent.map(\.currency) == ["KZT", "USD"])
        #expect(w.spent[0].amount == 64000)
        #expect(w.spent[0].median3 == 196000)
        #expect(w.spent[1].median3 == nil)
    }

    /// A source that fails keeps its part of the week shown before.
    @Test func weekKeepsAFailedPart() {
        let before = TodayModel.week(foodWeek, report, summaries, habitWeek)
        let w = TodayModel.week(nil, nil, summaries, nil, previous: before)
        #expect(w.kcalPerDay == 2000)
        #expect(w.spent.map(\.currency) == ["KZT", "USD"])
        #expect(w.habits.count == 2)
        #expect(w.sleepAvgMinutes == 430)
    }

    @Test func weekHabits() {
        let w = TodayModel.week(nil, nil, nil, habitWeek)
        #expect(w.habits.map(\.title) == ["Растяжка", "Бассейн"])
        #expect(w.habits.map(\.count) == ["3/7", "2/3"])
        #expect(w.habits.map(\.done) == [false, false])
    }

    @Test func meDecodesWithoutEnvelope() throws {
        let me = try Me.decode(Data("""
        {"user": {"id": "u1", "email": "michael@tarassov.me", "first_name": null, "last_name": null,
                  "full_name": "Michael", "confirmed": true, "role_id": 1,
                  "created_at": "2026-01-01", "updated_at": "2026-01-01"}}
        """.utf8))
        #expect(me.user.email == "michael@tarassov.me")
    }

    @Test func demoMatchesDesign() {
        let s = TodayModel.Snapshot.demo.sections
        #expect(s.map(\.title) == ["Задачи", "Цели", "Проекты", "Учеба", "GitHub", "Поездки", "Freelance", "Медархив", "Заметки"])
        #expect(s.map(\.note) == ["3 на сегодня, 1 просрочена, входящих 5", "AWS Solutions Architect: 64%", "", "", "",
                                  "Тбилиси через 18 дней", "", "", ""])
        #expect(TodayModel(demo: true).email == "michael@tarassov.me")
    }
}
