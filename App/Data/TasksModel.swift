import Foundation
import Observation

// MARK: Wire (schemas Task, TaskAgenda, TaskNote)

/// One task as the Tasks screen reads it (schema Task).
struct TaskItem: Decodable, Sendable, Identifiable, Equatable {
    struct Repeat: Decodable, Sendable, Equatable {
        /// daily, weekly, monthly or every_n_days.
        let kind: String
        var weekdays: [Int]?
        var day: Int?
        var every: Int?
    }

    let id: String
    var title: String
    var area: String
    var due: String?
    /// HH:MM in the person's zone, with a due day only.
    var dueTime: String?
    var nextStep: String
    var note: String
    /// open, in_progress or done.
    var status: String
    var projectTitle: String?
    var goalTitle: String?
    var `repeat`: Repeat?

    var done: Bool { status == "done" }
}

/// GET tasks/agenda for one day, every list of it.
struct TasksAgenda: Decodable, Sendable {
    let date: String
    let late: [TaskItem]
    let soon: [TaskItem]
    let dated: [TaskItem]
    let someday: [TaskItem]
    let doneToday: [TaskItem]
}

/// A thought in the inbox (schema TaskNote, GET tasks/notes).
struct InboxNote: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    var text: String
    let createdAt: String
}

// MARK: Model

/// The Tasks section: the agenda of today by its lists and the inbox of
/// thoughts. New tasks come through the input sheet ("Задача").
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET tasks/agenda {date, tz}, GET
/// tasks/notes (the inbox). Writes, through the outbox: PATCH
/// tasks/items/{id} (done, reopened, edited), DELETE tasks/items/{id}, POST
/// tasks/notes {text}, PATCH tasks/notes/{id} {status: archived}.
@MainActor
@Observable
final class TasksModel {
    struct Snapshot: Equatable {
        var late: [TaskItem] = []
        var today: [TaskItem] = []
        /// Due in the next two days.
        var soon: [TaskItem] = []
        var later: [TaskItem] = []
        var someday: [TaskItem] = []
        var done: [TaskItem] = []
        var inbox: [InboxNote] = []

        var open: [TaskItem] { late + today + soon + later + someday }
        var empty: Bool { open.isEmpty && done.isEmpty && inbox.isEmpty }

        func task(_ id: String) -> TaskItem? { (open + done).first { $0.id == id } }
    }

    private(set) var phase: Phase = .loading
    private(set) var day = Snapshot()

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()
    private var served = Snapshot()
    private var servedDate = Day.string()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            servedDate = FoodModel.Snapshot.demoDate
            served = .demo
            day = .demo
            phase = .shown
        }
    }

    /// The day the lists are of.
    var date: String { servedDate }

    func reload() async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let date = Day.string()
        async let a: TasksAgenda? = fetch("tasks/agenda", ["date": date, "tz": Day.zone])
        async let n: [InboxNote]? = fetch("tasks/notes", ["status": "inbox", "limit": "200"])
        let (agenda, inbox) = await (a, n)
        guard ticket == self.ticket else { return }
        if agenda == nil && inbox == nil && phase == .loading && link.offline { return }
        served = Self.snapshot(agenda, inbox: inbox, date: date)
        servedDate = date
        day = overlaid()
        phase = .shown
    }

    // MARK: Writes

    func toggle(_ t: TaskItem) {
        let done = !t.done
        write(Write("PATCH", "tasks/items/\(t.id)", query: ["tz": Day.zone],
                    json: ["status": done ? "done" : "open"], effect: .taskStatus(id: t.id, done: done)))
    }

    /// The fields the task's card edits; an empty next step or note clears it.
    func edit(_ t: TaskItem, title: String, nextStep: String, note: String, due: String?) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let json: [String: Any] = ["title": title, "next_step": nextStep, "note": note,
                                   "due": due.map { $0 as Any } ?? NSNull()]
        write(Write("PATCH", "tasks/items/\(t.id)", query: ["tz": Day.zone], json: json,
                    effect: .taskEdit(id: t.id, title: title, nextStep: nextStep, note: note, due: due)))
    }

    func delete(_ t: TaskItem) {
        write(Write("DELETE", "tasks/items/\(t.id)", effect: .taskDeleted(id: t.id)))
    }

    /// A thought to the inbox, shown at once under the write's own id.
    func addToInbox(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let id = UUID().uuidString.lowercased()
        var w = Write("POST", "tasks/notes", json: ["text": text], effect: .inboxAdded(id: id, text: text))
        w.id = UUID(uuidString: id) ?? w.id
        write(w)
    }

    func archive(_ n: InboxNote) {
        write(Write("PATCH", "tasks/notes/\(n.id)", json: ["status": "archived"], effect: .inboxArchived(id: n.id)))
    }

    private func write(_ w: Write) {
        guard phase == .shown, let effect = w.effect else { return }
        if demo {
            Self.apply([effect], to: &served, date: servedDate)
            day = served
            return
        }
        link.outbox.send(w)
        day = overlaid()
    }

    private func overlaid() -> Snapshot {
        var s = served
        Self.apply(link.outbox.effects, to: &s, date: servedDate)
        return s
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:]) async -> T? {
        try? await link.get(path, q)
    }

    // MARK: Building

    /// The agenda's lists as the screen shows them: today apart from the
    /// next two days.
    nonisolated static func snapshot(_ a: TasksAgenda?, inbox: [InboxNote]?, date: String) -> Snapshot {
        var s = Snapshot()
        if let a {
            s.late = a.late
            s.today = a.soon.filter { $0.due == date }.sorted(by: byTime)
            s.soon = a.soon.filter { $0.due != date }
            s.later = a.dated
            s.someday = a.someday
            s.done = a.doneToday
        }
        s.inbox = inbox ?? []
        return s
    }

    /// Timed tasks of a day first, by their time.
    nonisolated private static func byTime(_ a: TaskItem, _ b: TaskItem) -> Bool {
        switch (a.dueTime, b.dueTime) {
        case let (x?, y?): x < y
        case (_?, nil): true
        default: false
        }
    }

    /// Which list an open task belongs to on `date`.
    nonisolated static func file(_ t: TaskItem, into s: inout Snapshot, date: String) {
        guard let due = t.due else { s.someday.insert(t, at: 0); return }
        if due < date { s.late.append(t); return }
        if due == date { s.today.append(t); s.today.sort(by: byTime); return }
        if due <= Day.string(2, from: Day.date(date) ?? .now) { s.soon.append(t); return }
        s.later.append(t)
    }

    nonisolated private static func remove(_ id: String, from s: inout Snapshot) -> TaskItem? {
        var found: TaskItem?
        for path in [\Snapshot.late, \.today, \.soon, \.later, \.someday, \.done] as [WritableKeyPath<Snapshot, [TaskItem]>] {
            if let i = s[keyPath: path].firstIndex(where: { $0.id == id }) {
                found = s[keyPath: path].remove(at: i)
            }
        }
        return found
    }

    /// The writes still in the outbox laid over the served lists.
    nonisolated static func apply(_ effects: [Effect], to s: inout Snapshot, date: String) {
        for effect in effects {
            switch effect {
            case let .taskStatus(id, done):
                guard var t = remove(id, from: &s) else { continue }
                t.status = done ? "done" : "open"
                if done { s.done.insert(t, at: 0) } else { file(t, into: &s, date: date) }
            case let .taskEdit(id, title, nextStep, note, due):
                guard var t = remove(id, from: &s) else { continue }
                t.title = title
                t.nextStep = nextStep
                t.note = note
                if due != t.due { t.dueTime = nil }
                t.due = due
                if t.done { s.done.insert(t, at: 0) } else { file(t, into: &s, date: date) }
            case let .taskDeleted(id):
                _ = remove(id, from: &s)
            case let .inboxAdded(id, text):
                if !s.inbox.contains(where: { $0.id == id }) {
                    s.inbox.insert(InboxNote(id: id, text: text, createdAt: ""), at: 0)
                }
            case let .inboxArchived(id):
                s.inbox.removeAll { $0.id == id }
            default:
                continue
            }
        }
    }
}

extension TasksModel.Snapshot {
    nonisolated static let demo: Self = {
        func t(_ id: String, _ title: String, due: String?, time: String? = nil, next: String = "",
               project: String? = nil, status: String = "open", repeats: Bool = false) -> TaskItem {
            TaskItem(id: id, title: title, area: "projects", due: due, dueTime: time, nextStep: next, note: "",
                     status: status, projectTitle: project, goalTitle: nil,
                     repeat: repeats ? .init(kind: "weekly", weekdays: [1]) : nil)
        }
        return .init(
            late: [t("1", "Продлить страховку", due: "2026-11-06", next: "Позвонить в «Номад»")],
            today: [
                t("2", "Созвон с клиентом", due: "2026-11-09", time: "11:00", project: "Freelance"),
                t("3", "Отчет по расходам", due: "2026-11-09", time: "17:00"),
                t("4", "Модуль 4 курса AWS", due: "2026-11-09", project: "AWS SAA"),
            ],
            soon: [t("5", "Оплатить интернет", due: "2026-11-10", repeats: true)],
            later: [t("6", "Билеты в Тбилиси", due: "2026-11-20")],
            someday: [t("7", "Разобрать фото за лето", due: nil)],
            done: [t("8", "Утренняя разминка", due: "2026-11-09", status: "done", repeats: true)],
            inbox: [
                InboxNote(id: "n1", text: "Подарок маме на день рождения", createdAt: ""),
                InboxNote(id: "n2", text: "Посмотреть доклад про SwiftData", createdAt: ""),
            ])
    }()
}
