import Foundation
import Observation

// MARK: Wire (life-os-cpp src/api/ProjectsController.cpp, repositories/tasks/ProjectRepository.hpp)

/// A project or a course: tasks grouped under it, with the server's counts,
/// progress and next step.
struct ProjectItem: Decodable, Sendable, Identifiable, Equatable {
    struct Next: Decodable, Sendable, Equatable {
        let id: String
        let title: String
        let due: String?
    }

    let id: String
    /// project or course.
    let kind: String
    let name: String
    let code: String?
    let description: String?
    let link: String?
    /// planned, active or done for a course; active, paused or done for a project.
    var status: String
    let platform: String?
    let startsOn: String?
    let endsOn: String?
    let certificate: String?
    let deadline: String?
    /// p1, p2 or p3.
    let priority: String?
    /// Done steps without a repeat rule, in percent; nil without such steps.
    var progress: Int?
    var open: Int
    var done: Int
    let next: Next?

    var course: Bool { kind == "course" }
}

// MARK: Model

/// Learning and Projects: the courses and the projects, both projects of
/// tasks/projects told apart by kind; one opened with its steps (tasks with
/// its project_id) and, for a course, its notes. Learning also shows the
/// LeetCode profile and the notes of learning topics (leetcode, knowledge,
/// book, media) from `NotesModel`.
///
/// Sources: GET tasks/projects, GET tasks/items {project}, GET notes
/// {project}, GET leetcode/profile. Writes through the outbox: PATCH
/// tasks/projects/{id} {status}, POST tasks/items {title, area, project_id}
/// (area growth for a course step, projects for a project's), PATCH
/// tasks/items/{id} {status}.
@MainActor
@Observable
final class ProjectsModel {
    nonisolated static let courseStatuses = ["planned", "active", "done"]
    nonisolated static let projectStatuses = ["active", "paused", "done"]
    nonisolated static let learningTopics = ["leetcode", "knowledge", "book", "media"]

    private(set) var phase: Phase = .loading
    private(set) var items: [ProjectItem] = []
    private(set) var steps: [String: [TaskItem]] = [:]
    /// A course's notes, by course id.
    private(set) var notes: [String: [NoteItem]] = [:]
    private(set) var leetcode: LeetCodeProfile?

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            items = Self.demoItems
            steps = Self.demoSteps
            leetcode = LeetCodeProfile(username: "demo", total: 214, easy: 98, medium: 101, hard: 15)
            phase = .shown
        }
    }

    var date: String { demo ? FoodModel.Snapshot.demoDate : Day.string() }
    /// Courses under way first, then planned, then done.
    var courses: [ProjectItem] { Self.ordered(items.filter(\.course), by: ["active", "planned", "done"]) }
    var projects: [ProjectItem] { Self.ordered(items.filter { !$0.course }, by: Self.projectStatuses) }

    /// The menu's lines.
    var learningNote: String {
        let active = courses.filter { $0.status == "active" }
        if let c = active.first { return c.name + (c.progress.map { ": \($0)%" } ?? "") }
        return leetcode?.total.map { "LeetCode: \($0) задач" } ?? ""
    }

    var projectsNote: String {
        let active = projects.filter { $0.status == "active" }.count
        return active > 0 ? Words.plural(active, "активный", "активных", "активных") : ""
    }

    func reload() async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        async let p: [ProjectItem]? = try? await link.get("tasks/projects")
        async let l: LeetCodeProfile?? = try? await link.get("leetcode/profile")
        let (list, profile) = await (p, l)
        guard ticket == self.ticket else { return }
        if list == nil && phase == .loading && link.offline { return }
        if var list {
            Self.apply(link.outbox.effects, to: &list)
            items = list
        }
        if let profile { leetcode = profile }
        phase = .shown
    }

    /// A project's steps and, for a course, its notes.
    func open(_ p: ProjectItem) async {
        guard !demo else { return }
        async let s: [TaskItem]? = try? await link.get("tasks/items", ["project": p.id, "limit": "200"])
        async let n: [NoteItem]? = p.course ? try? await link.get("notes", ["project": p.id, "limit": "100"]) : nil
        let (list, course) = await (s, n)
        if var list {
            Self.apply(link.outbox.effects, project: p.id, to: &list)
            steps[p.id] = list
        }
        if let course { notes[p.id] = course }
    }

    func setStatus(_ p: ProjectItem, _ status: String) {
        guard status != p.status else { return }
        let effect = Effect.projectStatus(id: p.id, status: status)
        Self.apply([effect], to: &items)
        guard !demo else { return }
        link.outbox.send(Write("PATCH", "tasks/projects/\(p.id)", json: ["status": status], effect: effect))
    }

    func toggle(_ t: TaskItem, of p: ProjectItem) {
        let effect = Effect.taskStatus(id: t.id, done: !t.done)
        if var list = steps[p.id] { Self.apply([effect], project: p.id, to: &list); steps[p.id] = list }
        if let i = items.firstIndex(where: { $0.id == p.id }) {
            items[i].open += t.done ? 1 : -1
            items[i].done += t.done ? -1 : 1
            if t.repeat == nil, items[i].open + items[i].done > 0 {
                let total = steps[p.id]?.filter { $0.repeat == nil } ?? []
                if !total.isEmpty { items[i].progress = 100 * total.filter(\.done).count / total.count }
            }
        }
        guard !demo else { return }
        link.outbox.send(Write("PATCH", "tasks/items/\(t.id)", query: ["tz": Day.zone],
                               json: ["status": t.done ? "open" : "done"], effect: effect))
    }

    func addStep(_ title: String, to p: ProjectItem) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let area = p.course ? "growth" : "projects"
        var w = Write("POST", "tasks/items", query: ["tz": Day.zone],
                      json: ["title": title, "area": area, "project_id": p.id])
        let effect = Effect.projectStep(project: p.id, tempId: w.id.uuidString.lowercased(), title: title, area: area)
        w.effect = effect
        var list = steps[p.id] ?? []
        Self.apply([effect], project: p.id, to: &list)
        steps[p.id] = list
        if let i = items.firstIndex(where: { $0.id == p.id }) { items[i].open += 1 }
        guard !demo else { return }
        link.outbox.send(w)
    }

    // MARK: Overlay

    nonisolated static func apply(_ effects: [Effect], to items: inout [ProjectItem]) {
        for case let .projectStatus(id, status) in effects {
            for i in items.indices where items[i].id == id { items[i].status = status }
        }
    }

    nonisolated static func apply(_ effects: [Effect], project: String, to list: inout [TaskItem]) {
        for e in effects {
            switch e {
            case let .taskStatus(id, done):
                for i in list.indices where list[i].id == id { list[i].status = done ? "done" : "open" }
            case let .projectStep(p, tempId, title, area) where p == project:
                guard !list.contains(where: { $0.id == tempId }) else { continue }
                list.append(TaskItem(id: tempId, title: title, area: area, due: nil, nextStep: "", note: "",
                                     status: "open", projectTitle: nil, goalTitle: nil))
            default:
                continue
            }
        }
    }

    /// By status in the given order, then as the server sent them (position).
    nonisolated static func ordered(_ list: [ProjectItem], by statuses: [String]) -> [ProjectItem] {
        list.enumerated().sorted {
            let a = statuses.firstIndex(of: $0.element.status) ?? 9, b = statuses.firstIndex(of: $1.element.status) ?? 9
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
    }

    // MARK: Words

    nonisolated static func statusTitle(_ s: String) -> String {
        switch s {
        case "planned": "В планах"
        case "active": "Идет"
        case "paused": "На паузе"
        case "done": "Готово"
        default: s
        }
    }

    nonisolated static func topicTitle(_ t: String) -> String {
        switch t {
        case "leetcode": "Разборы LeetCode"
        case "knowledge": "База знаний"
        case "book": "Книги"
        case "media": "Медиатека"
        default: t
        }
    }

    /// "Coursera · 7 из 11 · до 28 февр." for a course; "p1 · срок 1 дек.
    /// · 3 открытых" for a project.
    nonisolated static func note(_ p: ProjectItem, today: String) -> String {
        var parts: [String] = []
        if let platform = p.platform, !platform.isEmpty { parts.append(platform) }
        if let pr = p.priority, !p.course { parts.append(priorityTitle(pr)) }
        let total = p.open + p.done
        if total > 0 { parts.append("\(p.done) из \(total)") }
        if p.course, let end = p.endsOn {
            parts.append((end < today && p.status != "done" ? "срок прошел " : "до ") + Words.dayLabel(end, today: today))
        }
        if !p.course, let d = p.deadline {
            parts.append((d < today && p.status != "done" ? "срок прошел " : "срок ") + Words.dayLabel(d, today: today))
        }
        return parts.joined(separator: " · ")
    }

    nonisolated static func priorityTitle(_ p: String) -> String {
        switch p {
        case "p1": "важно"
        case "p2": "обычный"
        case "p3": "когда будет время"
        default: p
        }
    }
}

extension ProjectsModel {
    nonisolated static let demoItems: [ProjectItem] = [
        ProjectItem(id: "c1", kind: "course", name: "AWS Solutions Architect Associate", code: "aws-saa",
                    description: "Курс к сертификату весной", link: nil, status: "active", platform: "Udemy",
                    startsOn: "2026-09-01", endsOn: "2027-02-28", certificate: nil, deadline: nil, priority: nil,
                    progress: 64, open: 4, done: 7, next: .init(id: "cs1", title: "Модуль 8: VPC", due: "2026-11-09")),
        ProjectItem(id: "c2", kind: "course", name: "Designing Data-Intensive Applications", code: "ddia",
                    description: "", link: nil, status: "planned", platform: "Книга", startsOn: nil, endsOn: nil,
                    certificate: nil, deadline: nil, priority: nil, progress: nil, open: 0, done: 0, next: nil),
        ProjectItem(id: "p1", kind: "project", name: "CyberCapybara", code: "capybara", description: "",
                    link: nil, status: "active", platform: nil, startsOn: nil, endsOn: nil, certificate: nil,
                    deadline: "2026-12-01", priority: "p1", progress: 40, open: 3, done: 2,
                    next: .init(id: "ps1", title: "Лендинг", due: "2026-11-12")),
        ProjectItem(id: "p2", kind: "project", name: "Life OS iOS", code: "life-os-ios", description: "",
                    link: nil, status: "active", platform: nil, startsOn: nil, endsOn: nil, certificate: nil,
                    deadline: nil, priority: "p2", progress: 75, open: 2, done: 6, next: nil),
    ]

    nonisolated static let demoSteps: [String: [TaskItem]] = [
        "c1": [
            TaskItem(id: "cs1", title: "Модуль 8: VPC", area: "growth", due: "2026-11-09", nextStep: "", note: "",
                     status: "open", projectTitle: nil, goalTitle: nil),
            TaskItem(id: "cs2", title: "Модуль 9: Route 53", area: "growth", due: nil, nextStep: "", note: "",
                     status: "open", projectTitle: nil, goalTitle: nil),
            TaskItem(id: "cs3", title: "Модуль 7: S3", area: "growth", due: nil, nextStep: "", note: "",
                     status: "done", projectTitle: nil, goalTitle: nil),
        ],
        "p1": [
            TaskItem(id: "ps1", title: "Лендинг", area: "projects", due: "2026-11-12", nextStep: "", note: "",
                     status: "open", projectTitle: nil, goalTitle: nil),
        ],
    ]
}
