import Foundation
import Observation

// MARK: Wire (life-os-cpp src/api/TodayController.cpp, repositories/now)

/// The day's focus (the `focus` of GET today): a task, a goal or a line.
struct DayFocus: Decodable, Sendable, Equatable {
    let date: String
    /// task, goal or text.
    let kind: String
    let refId: String?
    let text: String?
    var done: Bool
    /// The task or goal it points at is gone.
    var missing: Bool?
}

/// GET today, only its focus and the day's note.
struct TodayFocusPart: Decodable, Sendable {
    let focus: DayFocus?
    /// nil when the server does not send the field (before life-os-cpp
    /// feat/ios-server-basics); `.some(nil)` when the day has no note.
    let note: String??

    private enum CodingKeys: String, CodingKey { case focus, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        focus = try c.decodeIfPresent(DayFocus.self, forKey: .focus)
        note = c.contains(.note) ? .some(try c.decodeIfPresent(String.self, forKey: .note)) : nil
    }
}

/// GET now/focus-stats: minutes of focus this week and by day.
struct FocusStats: Decodable, Sendable, Equatable {
    struct Day: Decodable, Sendable, Equatable {
        let date: String
        let minutes: Int
    }
    let weekMinutes: Int
    let days: [Day]?
    let longestMinutes: Int?
    let sessions: Int?
}

// MARK: Model

/// The focus of the day on Today: one thing to do (a task, a goal or a
/// line), ticked when done; a line about the day; a focus session timed
/// here and the minutes of focus this week.
///
/// Sources: GET today {date, tz} (its focus), GET now/focus-stats {tz}.
/// Writes through the outbox: PUT today/focus {date, kind, ref_id | text},
/// POST today/focus/done {date, done} (a task focus closes its task too),
/// DELETE today/focus {date}, PUT today/note {date, text}, DELETE
/// today/note {date}, POST now/focus-sessions {started_at, ended_at,
/// minutes, label}. The day's note comes in GET today as `note`; a server
/// without that field leaves the line kept on this device (UserDefaults).
@MainActor
@Observable
final class FocusModel {
    private(set) var focus: DayFocus?
    private(set) var stats: FocusStats?
    private(set) var note = ""
    /// A focus session under way since then.
    private(set) var started: Date?

    private let demo: Bool
    private let link = Link.shared
    private let defaults = UserDefaults.standard

    init(demo: Bool) {
        self.demo = demo
        if demo {
            focus = DayFocus(date: FoodModel.Snapshot.demoDate, kind: "text", refId: nil,
                             text: "Дописать раздел про EKS", done: false, missing: false)
            stats = FocusStats(weekMinutes: 380, days: nil, longestMinutes: 95, sessions: 6)
            note = "Хороший день, голова свежая"
        } else {
            note = defaults.string(forKey: Self.noteKey(Day.string())) ?? ""
            started = defaults.object(forKey: "focus-started") as? Date
        }
    }

    var date: String { demo ? FoodModel.Snapshot.demoDate : Day.string() }

    func reload() async {
        guard !demo else { return }
        let date = self.date
        async let d: TodayFocusPart? = try? await link.get("today", ["date": date, "tz": Day.zone])
        async let s: FocusStats? = try? await link.get("now/focus-stats", ["tz": Day.zone])
        let (part, st) = await (d, s)
        if let part {
            var f = part.focus
            Self.apply(link.outbox.effects, date: date, to: &f)
            focus = f
        }
        if let st { stats = st }
        if let queued = Self.queuedNote(link.outbox.pending, date: date) {
            note = queued
        } else if let part, let server = part.note {
            note = server ?? ""
            defaults.set(server, forKey: Self.noteKey(date))
        } else {
            note = defaults.string(forKey: Self.noteKey(date)) ?? note
        }
    }

    /// The day's note as the last queued write leaves it ("" for a removal),
    /// nil when no write of it waits.
    nonisolated static func queuedNote(_ pending: [Write], date: String) -> String? {
        var text: String?
        for w in pending where w.path == "today/note" {
            if w.method == "DELETE", w.query["date"] == date { text = "" }
            if w.method == "PUT", let body = w.body,
               let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               json["date"] as? String == date {
                text = json["text"] as? String ?? ""
            }
        }
        return text
    }

    /// A focus set or replaced: a task or a goal by id, or a line.
    func set(kind: String, ref: String?, text: String?) {
        let effect = Effect.focusSet(date: date, kind: kind, ref: ref, text: text)
        Self.apply([effect], date: date, to: &focus)
        guard !demo else { return }
        var json: [String: Any] = ["date": date, "kind": kind]
        if let ref { json["ref_id"] = ref }
        if let text { json["text"] = text }
        link.outbox.send(Write("PUT", "today/focus", json: json, effect: effect))
    }

    func toggleDone() {
        guard let f = focus else { return }
        let effect = Effect.focusDone(date: date, done: !f.done)
        Self.apply([effect], date: date, to: &focus)
        guard !demo else { return }
        link.outbox.send(Write("POST", "today/focus/done", json: ["date": date, "done": !f.done], effect: effect))
    }

    func clear() {
        let effect = Effect.focusCleared(date: date)
        Self.apply([effect], date: date, to: &focus)
        guard !demo else { return }
        link.outbox.send(Write("DELETE", "today/focus", query: ["date": date], effect: effect))
    }

    /// The day's line; empty removes it.
    func saveNote(_ text: String) {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard text != note else { return }
        note = text
        guard !demo else { return }
        defaults.set(text.isEmpty ? nil : text, forKey: Self.noteKey(date))
        link.outbox.send(text.isEmpty ? Write("DELETE", "today/note", query: ["date": date])
                                      : Write("PUT", "today/note", json: ["date": date, "text": text]))
    }

    func start() {
        started = .now
        if !demo { defaults.set(started, forKey: "focus-started") }
    }

    /// The session ends now; under a minute it is dropped, over four hours
    /// it is cut to four (the server's limit).
    func stop(label: String?) {
        guard let from = started else { return }
        started = nil
        defaults.removeObject(forKey: "focus-started")
        let to = min(Date.now, from.addingTimeInterval(4 * 3600))
        let minutes = Int(to.timeIntervalSince(from) / 60)
        guard minutes >= 1 else { return }
        stats = stats.map { var s = $0; s = FocusStats(weekMinutes: s.weekMinutes + minutes, days: s.days,
                                                        longestMinutes: max(s.longestMinutes ?? 0, minutes),
                                                        sessions: (s.sessions ?? 0) + 1); return s }
        guard !demo else { return }
        let iso = ISO8601DateFormatter()
        var json: [String: Any] = ["started_at": iso.string(from: from), "ended_at": iso.string(from: to),
                                   "minutes": minutes]
        if let label, !label.isEmpty { json["label"] = String(label.prefix(120)) }
        link.outbox.send(Write("POST", "now/focus-sessions", json: json))
    }

    nonisolated static func noteKey(_ date: String) -> String { "daynote-" + date }

    // MARK: Overlay

    nonisolated static func apply(_ effects: [Effect], date: String, to focus: inout DayFocus?) {
        for e in effects {
            switch e {
            case let .focusSet(d, kind, ref, text) where d == date:
                focus = DayFocus(date: d, kind: kind, refId: ref, text: text, done: false, missing: false)
            case let .focusDone(d, done) where d == date:
                focus?.done = done
            case let .focusCleared(d) where d == date:
                focus = nil
            default:
                continue
            }
        }
    }

    // MARK: Words

    /// "6 ч 20 мин", "45 мин".
    nonisolated static func minutes(_ m: Int) -> String {
        m >= 60 ? "\(m / 60) ч" + (m % 60 > 0 ? " \(m % 60) мин" : "") : "\(m) мин"
    }

    /// "25:04" for a running session.
    nonisolated static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds % 3600 / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
