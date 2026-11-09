import Foundation
import Observation

/// A note (schema Note). The list leaves `body` out; one note has it.
struct NoteItem: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    var title: String
    var summary: String
    var body: String?
    var topic: String
    var tags: [String]
    /// The day the note is about.
    var date: String?
    let createdAt: String
    var updatedAt: String
    /// Written on the phone, not on the server yet (never on the wire).
    var waiting = false

    enum CodingKeys: String, CodingKey {
        case id, title, summary, body, topic, tags, date, createdAt, updatedAt
    }

    /// The day shown in the list: its own date, else the day it was made.
    var day: String { date ?? String(createdAt.prefix(10)) }
}

/// The Notes section: the person's Markdown notes, newest first, by topic;
/// one note opened with its body, written or edited in place.
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET notes {limit, q}, GET
/// notes/{id}. Writes, through the outbox: POST notes {title, body, topic},
/// PATCH notes/{id} {title, body}, DELETE notes/{id}. A new note waits under
/// its write's id and can be edited once the server has it.
@MainActor
@Observable
final class NotesModel {
    private(set) var phase: Phase = .loading
    private(set) var notes: [NoteItem] = []
    /// Bodies of the notes opened, by id.
    private(set) var bodies: [String: String] = [:]

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()
    private var served: [NoteItem] = []

    init(demo: Bool) {
        self.demo = demo
        if demo {
            served = NotesModel.demo
            notes = served
            for n in served { bodies[n.id] = n.body }
            phase = .shown
        }
    }

    /// The topics in use, by how many notes have them; "" is no topic.
    var topics: [String] {
        let counts = Dictionary(grouping: notes.map(\.topic).filter { !$0.isEmpty }, by: { $0 }).mapValues(\.count)
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    func reload() async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let list: [NoteItem]? = try? await link.get("notes", ["limit": "200"])
        guard ticket == self.ticket else { return }
        if list == nil && phase == .loading && link.offline { return }
        served = list ?? served
        notes = overlaid()
        phase = .shown
    }

    /// The note's body: from the server (or the phone's copy without
    /// network), with a waiting edit laid over.
    func open(_ n: NoteItem) async {
        guard !demo, !n.waiting else { return }
        if let full: NoteItem = try? await link.get("notes/\(n.id)") {
            bodies[n.id] = full.body ?? ""
        }
        for case let .noteSaved(id, _, _, body, _) in link.outbox.effects where id == n.id {
            bodies[n.id] = body
        }
    }

    /// A new note (`note` nil) or the note edited. The title is the first
    /// line when none is given.
    func save(_ note: NoteItem?, title: String, body: String, topic: String = "") {
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        var title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { title = String(body.split(whereSeparator: \.isNewline).first ?? "").prefix(80).description }
        guard !title.isEmpty else { return }
        if let note {
            guard !note.waiting else { return }
            bodies[note.id] = body
            send(Write("PATCH", "notes/\(note.id)", json: ["title": title, "body": body],
                       effect: .noteSaved(id: note.id, tempId: note.id, title: title, body: body, topic: note.topic)))
        } else {
            var json: [String: Any] = ["title": title, "body": body, "date": Day.string()]
            if !topic.isEmpty { json["topic"] = topic }
            var w = Write("POST", "notes", json: json)
            let temp = w.id.uuidString.lowercased()
            w.effect = .noteSaved(id: nil, tempId: temp, title: title, body: body, topic: topic)
            bodies[temp] = body
            send(w)
        }
    }

    func delete(_ n: NoteItem) {
        guard !n.waiting else { return }
        send(Write("DELETE", "notes/\(n.id)", effect: .noteDeleted(id: n.id)))
    }

    private func send(_ w: Write) {
        if demo {
            if let e = w.effect { Self.apply([e], to: &served, today: Day.string()) }
            notes = served
            return
        }
        link.outbox.send(w)
        notes = overlaid()
    }

    private func overlaid() -> [NoteItem] {
        var n = served
        Self.apply(link.outbox.effects, to: &n, today: Day.string())
        return n
    }

    /// The writes still in the outbox laid over the served list.
    nonisolated static func apply(_ effects: [Effect], to notes: inout [NoteItem], today: String) {
        for effect in effects {
            switch effect {
            case let .noteSaved(id?, _, title, body, _):
                guard let i = notes.firstIndex(where: { $0.id == id }) else { continue }
                notes[i].title = title
                notes[i].body = body
            case let .noteSaved(nil, temp, title, body, topic):
                guard !notes.contains(where: { $0.id == temp }) else { continue }
                notes.insert(NoteItem(id: temp, title: title, summary: "", body: body, topic: topic, tags: [],
                                      date: today, createdAt: today, updatedAt: today, waiting: true), at: 0)
            case let .noteDeleted(id):
                notes.removeAll { $0.id == id }
            default:
                continue
            }
        }
    }

    /// The first lines of a body for the list, without Markdown marks.
    nonisolated static func preview(_ n: NoteItem) -> String? {
        if !n.summary.isEmpty { return n.summary }
        guard let body = n.body else { return nil }
        let lines = body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#>-*` ")) }
            .filter { !$0.isEmpty }
        let text = lines.prefix(2).joined(separator: " ")
        return text.isEmpty ? nil : String(text.prefix(140))
    }
}

extension NotesModel {
    nonisolated static let demo: [NoteItem] = [
        NoteItem(id: "d1", title: "Режим дня", summary: "Подъем в 7:00, фокус до обеда, вечер без экрана",
                 body: "## Утро\n\n- Подъем в 7:00\n- Вода, разминка\n- Фокус до обеда\n\n## Вечер\n\nБез экрана после 22:00.",
                 topic: "goals", tags: [], date: "2026-11-09", createdAt: "2026-11-01T08:00:00Z", updatedAt: "2026-11-09T08:00:00Z"),
        NoteItem(id: "d2", title: "LeetCode 238: произведение без себя", summary: "",
                 body: "Два прохода: префиксы слева, суффиксы справа. O(n) по времени, O(1) кроме ответа.",
                 topic: "leetcode", tags: ["arrays"], date: "2026-11-08", createdAt: "2026-11-08T19:00:00Z", updatedAt: "2026-11-08T19:00:00Z"),
        NoteItem(id: "d3", title: "Идея: трекер виз по дням", summary: "Шенген 90/180 в одном экране",
                 body: "Шенген 90/180 в одном экране, напоминание за 10 дней.",
                 topic: "idea", tags: [], date: "2026-11-05", createdAt: "2026-11-05T12:00:00Z", updatedAt: "2026-11-05T12:00:00Z"),
        NoteItem(id: "d4", title: "Конспект: Designing Data-Intensive Applications, гл. 5", summary: "",
                 body: "Репликация: лидер и последователи, задержка реплик, чтение своих записей.",
                 topic: "books", tags: [], date: "2026-11-02", createdAt: "2026-11-02T21:00:00Z", updatedAt: "2026-11-02T21:00:00Z"),
    ]
}
