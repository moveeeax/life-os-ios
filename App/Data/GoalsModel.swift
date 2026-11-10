import Foundation
import Observation

// MARK: Wire (schemas Goal, GoalProgress, GoalDetail)

/// A goal with its progress at the day asked for (schema Goal).
struct GoalItem: Decodable, Sendable, Identifiable, Equatable {
    struct Progress: Decodable, Sendable, Equatable {
        /// number, steps, count or binary.
        let kind: String
        /// Share of the time from start to due already gone, 0...1.
        let elapsed: Double
        let daysLeft: Int
        /// on_track, behind, passed or failed.
        let pace: String
        /// 0...1; null for a pass / fail goal.
        let progress: Double?
        var current: Double?
        var expected: Double?
        var done: Int?
        var total: Int?
        var target: Int?
    }

    let id: String
    let title: String
    /// number, steps, count or binary.
    let kind: String
    let why: String
    let startDate: String
    let due: String
    /// active, done or dropped.
    let status: String
    let unit: String
    let startValue: Double?
    let targetValue: Double?
    let targetCount: Int?
    /// pass or fail, a binary goal once decided.
    let result: String?
    var progress: Progress
}

/// One goal with what hangs on it (schema GoalDetail).
struct GoalDetail: Decodable, Sendable {
    struct Checkin: Decodable, Sendable, Identifiable, Equatable {
        let id: String
        let date: String
        let value: Double
        let note: String
    }
    struct Section: Decodable, Sendable, Identifiable {
        let id: String
        let name: String
        let position: Int
        var tasks: [TaskItem]
    }
    struct Milestone: Decodable, Sendable, Identifiable {
        let id: String
        let date: String
        let label: String
    }

    var checkins: [Checkin]
    var sections: [Section]
    var tasks: [TaskItem]
    let milestones: [Milestone]
}

// MARK: Model

/// The Goals section: the active goals with their pace; one goal opened with
/// its check-ins, milestones and tasks.
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET goals {status: active, date,
/// tz}, GET goals/{id} {date, tz}. Writes, through the outbox: POST
/// goals/{id}/checkins {value, date} (a number goal; a second one on the same
/// day replaces the first), PATCH tasks/items/{id} for its tasks.
@MainActor
@Observable
final class GoalsModel {
    private(set) var phase: Phase = .loading
    private(set) var goals: [GoalItem] = []
    /// Goals opened, by id.
    private(set) var details: [String: GoalDetail] = [:]
    private(set) var busy = false
    private(set) var problem: String?

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            goals = GoalsModel.demo
            details = GoalsModel.demoDetails
            phase = .shown
        }
    }

    func reload(fresh: Bool = false) async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let list: [GoalItem]? = try? await link.get("goals", ["status": "active", "date": Day.string(), "tz": Day.zone],
                                                    fresh: fresh)
        guard ticket == self.ticket else { return }
        if list == nil && phase == .loading && link.offline { return }
        goals = list ?? goals
        phase = .shown
    }

    func open(_ g: GoalItem) async {
        guard !demo else { return }
        guard var d: GoalDetail = try? await link.get("goals/\(g.id)", ["date": Day.string(), "tz": Day.zone]) else { return }
        Self.apply(link.outbox.effects, goal: g.id, to: &d)
        details[g.id] = d
    }

    /// Something new made online at once (POST `path`); true when the
    /// server took it. The lists are read again past the cache.
    func create(_ path: String, _ json: [String: Any]) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: json)
            _ = try await LifeOS.shared.call("POST", path, body: body)
            await reload(fresh: true)
            return true
        } catch {
            problem = SettingsModel.say(error)
            return false
        }
    }

    /// A number goal's value today; shown at once in the goal's check-ins.
    func checkin(_ g: GoalItem, value: Double) {
        let date = demo ? FoodModel.Snapshot.demoDate : Day.string()
        let effect = Effect.goalCheckin(goal: g.id, date: date, value: value)
        if var d = details[g.id] { Self.apply([effect], goal: g.id, to: &d); details[g.id] = d }
        if let i = goals.firstIndex(where: { $0.id == g.id }) { goals[i].progress.current = value }
        guard !demo else { return }
        link.outbox.send(Write("POST", "goals/\(g.id)/checkins", query: ["tz": Day.zone],
                               json: ["value": value, "date": date], effect: effect))
    }

    /// A task of the goal closed or opened again.
    func toggle(_ t: TaskItem, of g: GoalItem) {
        let effect = Effect.taskStatus(id: t.id, done: !t.done)
        if var d = details[g.id] { Self.apply([effect], goal: g.id, to: &d); details[g.id] = d }
        guard !demo else { return }
        link.outbox.send(Write("PATCH", "tasks/items/\(t.id)", query: ["tz": Day.zone],
                               json: ["status": t.done ? "open" : "done"], effect: effect))
    }

    /// The waiting check-ins and task ticks laid over a goal's detail.
    nonisolated static func apply(_ effects: [Effect], goal: String, to d: inout GoalDetail) {
        for e in effects {
            switch e {
            case let .goalCheckin(id, date, value) where id == goal:
                d.checkins.removeAll { $0.date == date }
                d.checkins.append(.init(id: "waiting-\(date)", date: date, value: value, note: ""))
                d.checkins.sort { $0.date < $1.date }
            case let .taskStatus(id, done):
                let status = done ? "done" : "open"
                for i in d.tasks.indices where d.tasks[i].id == id { d.tasks[i].status = status }
                for s in d.sections.indices {
                    for i in d.sections[s].tasks.indices where d.sections[s].tasks[i].id == id {
                        d.sections[s].tasks[i].status = status
                    }
                }
            default:
                continue
            }
        }
    }

    // MARK: Words

    /// "64 из 100 кг", "3 из 8 шагов", "12 из 30": where the goal stands.
    nonisolated static func standing(_ g: GoalItem) -> String? {
        let p = g.progress
        switch g.kind {
        case "number":
            guard let current = p.current, let target = g.targetValue else { return nil }
            let unit = g.unit.isEmpty ? "" : " " + g.unit
            return "\(Num.trim(current)) из \(Num.trim(target))\(unit)"
        case "steps":
            guard let done = p.done, let total = p.total else { return nil }
            return "\(done) из \(total) " + (total % 10 == 1 && total % 100 != 11 ? "шага" : "шагов")
        case "count":
            guard let done = p.done, let target = p.target ?? g.targetCount else { return nil }
            let unit = g.unit.isEmpty ? "" : " " + g.unit
            return "\(done) из \(target)\(unit)"
        default:
            switch g.result {
            case "pass": return "получилось"
            case "fail": return "не получилось"
            default: return "да или нет к сроку"
            }
        }
    }

    /// "в графике · 52 дня", "отстаю · 9 дней".
    nonisolated static func pace(_ g: GoalItem) -> String {
        let p = g.progress
        let pace = switch p.pace {
        case "on_track": "в графике"
        case "behind": "отстаю"
        case "passed": "срок прошел"
        case "failed": "не вышло"
        default: p.pace
        }
        guard p.daysLeft > 0 else { return pace }
        return pace + " · " + Words.plural(p.daysLeft, "день", "дня", "дней")
    }
}

extension GoalsModel {
    nonisolated static let demo: [GoalItem] = [
        GoalItem(id: "g1", title: "AWS Solutions Architect", kind: "steps", why: "Сертификат к весне",
                 startDate: "2026-09-01", due: "2027-02-28", status: "active", unit: "", startValue: nil,
                 targetValue: nil, targetCount: nil, result: nil,
                 progress: .init(kind: "steps", elapsed: 0.38, daysLeft: 111, pace: "on_track", progress: 0.64,
                                 done: 7, total: 11)),
        GoalItem(id: "g2", title: "Вес 78 кг", kind: "number", why: "", startDate: "2026-09-01",
                 due: "2026-12-31", status: "active", unit: "кг", startValue: 84, targetValue: 78, targetCount: nil,
                 result: nil,
                 progress: .init(kind: "number", elapsed: 0.58, daysLeft: 52, pace: "behind", progress: 0.42,
                                 current: 81.5, expected: 80.5)),
        GoalItem(id: "g3", title: "24 тренировки до Нового года", kind: "count", why: "", startDate: "2026-10-01",
                 due: "2026-12-31", status: "active", unit: "", startValue: nil, targetValue: nil, targetCount: 24,
                 result: nil,
                 progress: .init(kind: "count", elapsed: 0.43, daysLeft: 52, pace: "on_track", progress: 0.46,
                                 done: 11, target: 24)),
    ]

    nonisolated static let demoDetails: [String: GoalDetail] = [
        "g1": GoalDetail(checkins: [], sections: [
            .init(id: "s1", name: "Курс", position: 1, tasks: [
                TaskItem(id: "gt1", title: "Модуль 4: VPC", area: "growth", due: "2026-11-09", nextStep: "",
                         note: "", status: "open", projectTitle: nil, goalTitle: nil),
                TaskItem(id: "gt2", title: "Модуль 3: IAM", area: "growth", due: nil, nextStep: "", note: "",
                         status: "done", projectTitle: nil, goalTitle: nil),
            ]),
        ], tasks: [], milestones: [.init(id: "m1", date: "2027-01-15", label: "Пробный экзамен")]),
        "g2": GoalDetail(checkins: [
            .init(id: "c1", date: "2026-10-26", value: 82.4, note: ""),
            .init(id: "c2", date: "2026-11-02", value: 81.9, note: ""),
            .init(id: "c3", date: "2026-11-09", value: 81.5, note: ""),
        ], sections: [], tasks: [], milestones: []),
        "g3": GoalDetail(checkins: [], sections: [], tasks: [], milestones: []),
    ]
}
