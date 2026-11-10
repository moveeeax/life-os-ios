import Foundation
import Testing
@testable import LifeOS

@MainActor struct FocusTests {
    @Test func focusDecodesFromToday() throws {
        struct Part: Decodable { let focus: DayFocus? }
        let p = try Wire.decode(Part.self, from: Data("""
        {"data": {"focus": {"date": "2026-11-10", "kind": "task", "ref_id": "t1", "text": null, "done": false,
          "missing": false}, "errors": []}}
        """.utf8))
        #expect(p.focus?.refId == "t1")
        let none = try Wire.decode(Part.self, from: Data(#"{"data": {"focus": null, "errors": []}}"#.utf8))
        #expect(none.focus == nil)
        let s = try Wire.decode(FocusStats.self, from: Data("""
        {"data": {"week_minutes": 380, "days": [{"date": "2026-11-10", "minutes": 50}], "hours": [0],
          "longest_minutes": 95, "sessions": 6}}
        """.utf8))
        #expect(s.weekMinutes == 380)
    }

    @Test func overlayOnlyForItsDay() {
        var f: DayFocus?
        FocusModel.apply([.focusSet(date: "2026-11-10", kind: "text", ref: nil, text: "EKS"),
                          .focusDone(date: "2026-11-10", done: true),
                          .focusSet(date: "2026-11-09", kind: "text", ref: nil, text: "вчера")],
                         date: "2026-11-10", to: &f)
        #expect(f?.text == "EKS")
        #expect(f?.done == true)
        FocusModel.apply([.focusCleared(date: "2026-11-10")], date: "2026-11-10", to: &f)
        #expect(f == nil)
    }

    @Test func words() {
        #expect(FocusModel.minutes(380) == "6 ч 20 мин")
        #expect(FocusModel.minutes(120) == "2 ч")
        #expect(FocusModel.minutes(45) == "45 мин")
        #expect(FocusModel.clock(1504) == "25:04")
        #expect(FocusModel.clock(3725) == "1:02:05")
    }

    /// The note comes from GET today when the server sends it; a queued
    /// write of it wins until it is sent.
    @Test func noteFromTodayAndQueue() throws {
        let with = try Wire.decode(TodayFocusPart.self, from: Data(#"{"data": {"focus": null, "note": "Тихо", "errors": []}}"#.utf8))
        #expect(with.note == .some("Тихо"))
        let none = try Wire.decode(TodayFocusPart.self, from: Data(#"{"data": {"focus": null, "note": null, "errors": []}}"#.utf8))
        #expect(none.note == .some(nil))
        let old = try Wire.decode(TodayFocusPart.self, from: Data(#"{"data": {"focus": null, "errors": []}}"#.utf8))
        #expect(old.note == nil)
        let queue = [Write("PUT", "today/note", json: ["date": "2026-11-10", "text": "раз"]),
                     Write("PUT", "today/note", json: ["date": "2026-11-09", "text": "вчера"])]
        #expect(FocusModel.queuedNote(queue, date: "2026-11-10") == "раз")
        #expect(FocusModel.queuedNote(queue + [Write("DELETE", "today/note", query: ["date": "2026-11-10"])],
                                      date: "2026-11-10") == "")
        #expect(FocusModel.queuedNote([], date: "2026-11-10") == nil)
    }
}

@MainActor struct ServerCueTests {
    @Test func serverCuesMapToScreens() throws {
        let list = try Wire.decode([AniCueWire].self, from: Data("""
        {"data": [
          {"id": "meal-missing-lunch", "screen": "food", "text": "Обед еще не записан. Запишем?",
           "action": {"label": "Обед", "kind": "food", "payload": {"meal": "lunch"}}, "expires_at": "2026-11-11T00:00:00+05:00"},
          {"id": "sleep-short", "screen": "body", "text": "Сон 5 ч", "action": null, "expires_at": "x"},
          {"id": "agent-1", "screen": "tasks", "text": "?", "action": null, "expires_at": "x"},
          {"id": "agent-2", "screen": "money", "text": "Новый вид", "action": {"label": "Ок", "kind": "fly"}, "expires_at": "x"}
        ]}
        """.utf8))
        let cues = AniCues.server(list)
        #expect(cues.map(\.id) == ["meal-missing-lunch", "sleep-short", "agent-2"])
        #expect(cues[0].tab == .food && cues[0].kind == .food && cues[0].action == "Обед" && cues[0].server)
        #expect(cues[1].action == nil && cues[1].kind == nil)
        // An unknown button kind: the line stays, without its button.
        #expect(cues[2].action == nil)
        #expect(AniTalk.kindWord("add_food") == "еда")
    }
}
