import Foundation
import Testing
@testable import LifeOS

private func task(_ id: String, due: String?, time: String? = nil, status: String = "open") -> TaskItem {
    TaskItem(id: id, title: "T\(id)", area: "projects", due: due, dueTime: time, nextStep: "", note: "",
             status: status, projectTitle: nil, goalTitle: nil, repeat: nil)
}

@MainActor struct TasksNotesTests {
    @Test func agendaDecodesAndSplitsToday() throws {
        let a = try Wire.decode(TasksAgenda.self, from: Data("""
        {"data": {"date": "2026-11-10", "tz": "Asia/Almaty",
          "late": [], "dated": [], "someday": [], "done_today": [],
          "review": {"no_next_step": [], "stale": []},
          "soon": [
            {"id": "a", "title": "Позже днем", "area": "projects", "effort": null, "due": "2026-11-10",
             "due_time": "17:00", "next_step": "", "note": "", "status": "open", "project_title": null,
             "goal_title": null, "repeat": {"kind": "weekly", "weekdays": [2]}},
            {"id": "b", "title": "Утром", "area": "health", "effort": null, "due": "2026-11-10",
             "due_time": "09:00", "next_step": "шаг", "note": "", "status": "open", "project_title": "AWS",
             "goal_title": null, "repeat": null},
            {"id": "c", "title": "Завтра", "area": "finance", "effort": null, "due": "2026-11-11",
             "due_time": null, "next_step": "", "note": "", "status": "open", "project_title": null,
             "goal_title": null, "repeat": null}
          ]}}
        """.utf8))
        let s = TasksModel.snapshot(a, inbox: [], date: "2026-11-10")
        #expect(s.today.map(\.id) == ["b", "a"])
        #expect(s.soon.map(\.id) == ["c"])
        #expect(s.today[1].repeat?.kind == "weekly")
        #expect(TaskRow.subtitle(s.today[0], today: "2026-11-10") == "9:00 · шаг · AWS")
    }

    @Test func doneMovesAndReopenFilesByDay() {
        var s = TasksModel.Snapshot(late: [task("1", due: "2026-11-01")], today: [task("2", due: "2026-11-10")],
                                    someday: [task("3", due: nil)])
        TasksModel.apply([.taskStatus(id: "2", done: true)], to: &s, date: "2026-11-10")
        #expect(s.today.isEmpty)
        #expect(s.done.map(\.id) == ["2"])
        TasksModel.apply([.taskStatus(id: "2", done: false)], to: &s, date: "2026-11-10")
        #expect(s.today.map(\.id) == ["2"])
        #expect(s.done.isEmpty)
    }

    @Test func editMovesBetweenListsAndDeleteRemoves() {
        var s = TasksModel.Snapshot(someday: [task("3", due: nil)])
        TasksModel.apply([.taskEdit(id: "3", title: "Новое", nextStep: "n", note: "", due: "2026-11-11")],
                         to: &s, date: "2026-11-10")
        #expect(s.someday.isEmpty)
        #expect(s.soon.first?.title == "Новое")
        TasksModel.apply([.taskEdit(id: "3", title: "Новое", nextStep: "n", note: "", due: "2026-12-01")],
                         to: &s, date: "2026-11-10")
        #expect(s.later.map(\.id) == ["3"])
        TasksModel.apply([.taskDeleted(id: "3")], to: &s, date: "2026-11-10")
        #expect(s.open.isEmpty)
    }

    @Test func inboxAddedOnceAndArchived() {
        var s = TasksModel.Snapshot()
        TasksModel.apply([.inboxAdded(id: "x", text: "мысль"), .inboxAdded(id: "x", text: "мысль")], to: &s, date: "")
        #expect(s.inbox.map(\.text) == ["мысль"])
        TasksModel.apply([.inboxArchived(id: "x")], to: &s, date: "")
        #expect(s.inbox.isEmpty)
    }

    @Test func notesOverlay() {
        var n = NotesModel.demo
        NotesModel.apply([.noteSaved(id: nil, tempId: "t", title: "Новая", body: "текст", topic: ""),
                          .noteSaved(id: "d1", tempId: "d1", title: "Режим", body: "b", topic: "goals"),
                          .noteDeleted(id: "d2")], to: &n, today: "2026-11-10")
        #expect(n.first?.id == "t")
        #expect(n.first?.waiting == true)
        #expect(n.first(where: { $0.id == "d1" })?.title == "Режим")
        #expect(!n.contains { $0.id == "d2" })
    }

    @Test func noteDecodesWithoutBody() throws {
        let list = try Wire.decode([NoteItem].self, from: Data("""
        {"data": [{"id": "1", "slug": "a", "title": "A", "summary": "", "status": "private", "topic": "",
          "tags": [], "date": null, "project_id": null, "task_id": null, "project_title": null,
          "project_kind": null, "deal_id": null, "deal_title": null, "published_at": null,
          "created_at": "2026-11-08T10:00:00Z", "updated_at": "2026-11-08T10:00:00Z"}],
         "total": 1, "topics": [], "tags": []}
        """.utf8))
        #expect(list.first?.body == nil)
        #expect(list.first?.day == "2026-11-08")
        #expect(list.first?.waiting == false)
    }

    @Test func markdownBlocks() {
        let b = MarkdownText.blocks("# Утро\n\n- вода\n- [x] разминка\n1. фокус\n\nпервая\nвторая\n> цитата\n```\nlet x = 1\n```")
        #expect(b == [.heading(1, "Утро"), .item("•", "вода"), .item("☑", "разминка"), .item("1.", "фокус"),
                      .text("первая вторая"), .quote("цитата"), .code("let x = 1")])
    }

    @Test func preview() {
        let n = NoteItem(id: "1", title: "t", summary: "", body: "## Заголовок\n- пункт\nтекст", topic: "",
                         tags: [], date: nil, createdAt: "", updatedAt: "")
        #expect(NotesModel.preview(n) == "Заголовок пункт")
    }
}

@MainActor struct GoalsTravelTests {
    @Test func goalWords() {
        let g = GoalsModel.demo
        #expect(GoalsModel.standing(g[0]) == "7 из 11 шагов")
        #expect(GoalsModel.standing(g[1]) == "81,5 из 78 кг")
        #expect(GoalsModel.standing(g[2]) == "11 из 24")
        #expect(GoalsModel.pace(g[1]) == "отстаю · 52 дня")
    }

    @Test func checkinReplacesTheDay() {
        var d = GoalsModel.demoDetails["g2"]!
        GoalsModel.apply([.goalCheckin(goal: "g2", date: "2026-11-09", value: 81.2),
                          .goalCheckin(goal: "other", date: "2026-11-10", value: 1)], goal: "g2", to: &d)
        #expect(d.checkins.count == 3)
        #expect(d.checkins.last?.value == 81.2)
    }

    @Test func goalDecodes() throws {
        let g = try Wire.decode([GoalItem].self, from: Data("""
        {"data": [{"id": "1", "title": "Вес", "area": "health", "kind": "number", "why": "", "start_date": "2026-09-01",
          "due": "2026-12-31", "status": "active", "completed_at": null, "unit": "кг", "start_value": 84,
          "target_value": 78, "target_count": null, "result": null, "source": null, "source_why": null,
          "created_at": "x", "updated_at": "x",
          "progress": {"kind": "number", "elapsed": 0.5, "days_left": 52, "pace": "on_track", "progress": 0.4,
                       "current": 81.6, "current_date": "2026-11-09", "expected": 81, "gap": 0.6, "per_week": 0.4,
                       "stale": false}}], "count": 1}
        """.utf8))
        #expect(g.first?.progress.current == 81.6)
    }

    @Test func tripsSplitByDay() {
        let s = TravelModel.snapshot(TravelModel.demoTrips, counters: [], documents: TravelModel.demoDocuments,
                                     date: "2026-11-09")
        #expect(s.coming.map(\.name) == ["Тбилиси"])
        #expect(s.past.map(\.name) == ["Стамбул"])
        #expect(s.expiring.count == 1)
        #expect(TravelModel.when(TravelModel.demoTrips[0], date: "2026-11-09") == "через 18 дней")
        #expect(TravelModel.when(TravelModel.demoTrips[0], date: "2026-11-29") == "идет: 3-й день из 7")
    }

    @Test func tripMoneyNeverSummed() {
        #expect(TravelModel.money(TravelModel.demoTrips[1]) == "брони 980 $ · потрачено 21\u{202F}400 ₺ и 145 $")
    }

    @Test func momentOnce() {
        var t = TravelModel.demoTrips[0]
        let e = Effect.tripMoment(trip: "t1", tempId: "m", date: "2026-11-27", text: "x", place: "")
        TravelModel.apply([e, e], trip: "t1", to: &t)
        #expect(t.moments?.count == 1)
    }
}

@MainActor struct SettingsTests {
    @Test func miStatusDecodes() throws {
        let s = try Wire.decode(MiStatus.self, from: Data("""
        {"data": {"status": "ok", "account": "17***42", "region": "de", "region_detected": false,
          "linked_at": "2026-10-02T09:00:00Z", "last_ok_at": null, "last_error": null,
          "last_sync": {"id": 7, "status": "done", "finished_at": "2026-11-09T06:12:00Z"}}}
        """.utf8))
        #expect(s.regionDetected == false)
        #expect(s.lastSync?.id == 7)
        let none = try Wire.decode(MiStatus.self, from: Data(#"{"data": {"status": "none"}}"#.utf8))
        #expect(none.account == nil)
    }

    @Test func linkStartAndStatusesDecode() throws {
        let l = try Wire.decode(MiLinkStart.self, from: Data("""
        {"data": {"link_id": "a", "qr_png_base64": "", "confirm_url": "https://account.xiaomi.com/x",
          "expires_in_seconds": 180, "expires_at": "2026-11-10T10:00:00Z"}}
        """.utf8))
        #expect(l.confirmUrl.hasPrefix("https://account.xiaomi.com"))
        let g = try Wire.decode(GithubStatus.self, from: Data("""
        {"data": {"configured": true, "linked": false, "login": null, "scopes": [], "linked_at": null,
          "synced_at": null, "sync_error": null, "org_hint": null}}
        """.utf8))
        #expect(!g.linked)
        let lc = try Wire.decode(LeetCodeProfile?.self, from: Data(#"{"data": null}"#.utf8))
        #expect(lc == nil)
    }

    @Test func words() {
        #expect(SettingsModel.miLinkError("different_account").hasPrefix("Подтвержден другой"))
        #expect(SettingsModel.regionTitle("de") == "Европа")
        #expect(SettingsModel.scopeTitle("read") == "только чтение")
        #expect(SettingsModel.syncWord("succeeded") == "успешно")
        #expect(SettingsModel.syncWord("failed") == "с ошибкой")
        #expect(SettingsModel.syncOK("succeeded") && !SettingsModel.syncOK("failed"))
    }
}
