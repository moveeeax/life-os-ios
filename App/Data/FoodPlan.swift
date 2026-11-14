import Foundation
import Observation

// MARK: Wire (life-os-cpp feat/food-plan: GET/PUT/DELETE food/plan, GET/PUT food/plan/template)

/// A planned meal: when, what, how much, which diary meal it stands for;
/// `eaten` on a day's row only (the diary has an entry of that meal).
struct FoodPlanRow: Codable, Sendable, Equatable, Identifiable {
    var time: String
    var title: String
    var kcal: Double
    var proteinG: Double?
    /// breakfast, lunch, dinner or snack.
    var meal: String
    var eaten: Bool?

    var id: String { time + "|" + title }

    /// As PUT food/plan and PUT food/plan/template take it (FoodPlanMealInput).
    var json: [String: Any] {
        var j: [String: Any] = ["time": time, "title": title, "kcal": kcal, "meal": meal]
        if let proteinG { j["protein_g"] = proteinG }
        return j
    }
}

/// One weekday's template, 1 Monday to 7 Sunday.
struct FoodPlanTemplate: Decodable, Sendable, Equatable {
    let weekday: Int
    let meals: [FoodPlanRow]
}

/// GET, PUT and DELETE food/plan (schema FoodPlanDay): the day's rows and
/// where they come from, `day` (its own plan), `template` or `none`.
struct FoodPlanDay: WholeAnswer, Sendable {
    let data: [FoodPlanRow]
    let source: String?
}

// MARK: Model

/// The "План" pill of Food: the day's meal plan by the clock (the day's own,
/// else its weekday's template), each row ticked when the diary has its
/// meal, and the week's templates by their calories.
///
/// GET food/plan {date, tz} gives the day's rows; GET food/plan/template the
/// seven weekdays. A server without the module answers 404 and the pill is
/// not shown. Saving is straight to the server (PUT food/plan {date, meals}
/// for one day, PUT food/plan/template {weekday, meals} for every such
/// weekday, DELETE food/plan {date} back to the template); the plan is read
/// again after.
@MainActor
@Observable
final class FoodPlanModel {
    /// The server has the plan module.
    private(set) var available = false
    private(set) var rows: [FoodPlanRow] = []
    /// Seven templates, Monday first; a weekday without one has no meals.
    private(set) var week: [FoodPlanTemplate] = []
    private(set) var date = ""
    /// FoodPlanDay.source; nil before the server sent it.
    private(set) var source: String?
    private(set) var busy = false
    private(set) var problem: String?

    private let demo: Bool
    private let link = Link.shared

    init(demo: Bool) {
        self.demo = demo
        if demo {
            available = true
            date = FoodModel.Snapshot.demoDate
            rows = Self.demoRows
            week = (1...7).map { FoodPlanTemplate(weekday: $0, meals: $0 <= 5 ? Self.demoRows : Self.demoWeekend) }
        }
    }

    func reload(date: String, fresh: Bool = false) async {
        guard !demo else { return }
        let q = ["date": date, "tz": Day.zone]
        do {
            async let day: FoodPlanDay = link.get("food/plan", q, fresh: fresh)
            async let templates: [FoodPlanTemplate] = link.get("food/plan/template", [:], fresh: fresh)
            let (d, t) = try await (day, templates)
            rows = d.data.sorted { $0.time < $1.time }
            source = d.source
            week = t
            self.date = date
            available = true
        } catch LifeOS.Failure.api(404, _, _) {
            available = false
        } catch {
            // Kept as it was: no network shows the last plan.
        }
    }

    /// The day follows its own plan rather than its weekday's template.
    var ownDay: Bool {
        if let source { return source == "day" }
        guard let t = template(Self.weekday(date)) else { return !rows.isEmpty }
        return Self.strip(rows) != Self.strip(t.meals)
    }

    func template(_ weekday: Int) -> FoodPlanTemplate? { week.first { $0.weekday == weekday } }

    /// Saves the rows for the day only, or as the template of its weekday.
    func save(_ meals: [FoodPlanRow], weekday: Int?, date: String) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            // `date` with a template: the server answers with that day too.
            let json: [String: Any] = weekday.map { ["weekday": $0, "meals": meals.map(\.json), "date": date] }
                ?? ["date": date, "meals": meals.map(\.json)]
            let path = weekday == nil ? "food/plan" : "food/plan/template"
            let body = try JSONSerialization.data(withJSONObject: json)
            let answer = try await LifeOS.shared.call("PUT", path, body: body)
            link.touched("food/plan")
            if weekday == nil {
                // PUT food/plan answers with the day, read from the primary.
                show(try Wire.decode(FoodPlanDay.self, from: answer))
            } else {
                let laid = Self.afterSave(meals, weekday: weekday, date: date, rows: rows, source: source, week: week)
                week = laid.week
                if let day = Self.dayWritten(answer) {
                    show(day)
                } else {
                    // A server before `day` in this answer (life-os-cpp PR
                    // 279): a GET of the day right now may come from a
                    // replica without the write, so the day is laid here.
                    (rows, source) = (laid.rows, laid.source)
                }
            }
            return true
        } catch {
            problem = Self.say(error)
            return false
        }
    }

    /// The day's own plan dropped: its weekday's template applies again.
    func useTemplate(date: String) async {
        guard !demo else { return }
        busy = true
        defer { busy = false }
        do {
            let answer = try await LifeOS.shared.call("DELETE", "food/plan", query: ["date": date])
            link.touched("food/plan")
            // DELETE food/plan answers with the day as it is now.
            show(try Wire.decode(FoodPlanDay.self, from: answer))
        } catch {
            problem = Self.say(error)
        }
    }

    /// PUT food/plan/template: `day` is the plan of the `date` sent along.
    private struct TemplateWritten: WholeAnswer {
        let day: FoodPlanDay?
    }

    /// The day in the answer to a template write; nil from a server that
    /// answers with the template only.
    nonisolated static func dayWritten(_ answer: Data) -> FoodPlanDay? {
        (try? Wire.decode(TemplateWritten.self, from: answer))?.day
    }

    private func show(_ day: FoodPlanDay) {
        rows = day.data.sorted { $0.time < $1.time }
        source = day.source
    }

    // MARK: After a write

    struct Written: Equatable {
        var rows: [FoodPlanRow]
        var source: String?
        var week: [FoodPlanTemplate]
    }

    /// The plan as a save leaves it: the day's own rows, or the weekday's
    /// template, which is the day's plan too unless the day has its own.
    nonisolated static func afterSave(_ meals: [FoodPlanRow], weekday: Int?, date: String, rows: [FoodPlanRow],
                                      source: String?, week: [FoodPlanTemplate]) -> Written {
        let sorted = meals.sorted { $0.time < $1.time }
        guard let weekday else { return Written(rows: ticked(sorted, from: rows), source: "day", week: week) }
        var w = week.filter { $0.weekday != weekday }
        w.append(FoodPlanTemplate(weekday: weekday, meals: sorted.map { var r = $0; r.eaten = nil; return r }))
        w.sort { $0.weekday < $1.weekday }
        let follows = weekday == Self.weekday(date) && source != "day"
        return Written(rows: follows ? ticked(sorted, from: rows) : rows,
                   source: follows ? (sorted.isEmpty ? "none" : "template") : source, week: w)
    }

    /// New rows ticked as the old ones of the same meal were: the diary
    /// has not changed, only the plan.
    nonisolated static func ticked(_ new: [FoodPlanRow], from old: [FoodPlanRow]) -> [FoodPlanRow] {
        new.map { r in
            var r = r
            r.eaten = old.first { $0.meal == r.meal }?.eaten ?? r.eaten
            return r
        }
    }

    // MARK: Words

    nonisolated static func say(_ error: Error) -> String {
        switch error {
        case LifeOS.Failure.transport: "Нет сети. План сохраняется сразу на сервере."
        case let LifeOS.Failure.api(_, code, message) where code == "validation_failed" || code.hasPrefix("invalid"):
            message.isEmpty ? "Проверь время и калории." : message
        case let LifeOS.Failure.api(_, code, message): message.isEmpty ? code : message
        default: "Не получилось сохранить план."
        }
    }

    /// 1 Monday ... 7 Sunday of a YYYY-MM-DD day.
    nonisolated static func weekday(_ date: String) -> Int {
        guard let d = Day.date(date) else { return 1 }
        let w = Day.calendar.component(.weekday, from: d)  // 1 Sunday
        return w == 1 ? 7 : w - 1
    }

    nonisolated static let weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    /// "8:30" from "08:30".
    nonisolated static func clock(_ hhmm: String) -> String {
        hhmm.hasPrefix("0") && hhmm.count == 5 ? String(hhmm.dropFirst()) : hhmm
    }

    /// "HH:MM" from what was typed ("8:30", "830", "8.30"), nil when it is not a time.
    nonisolated static func time(_ typed: String) -> String? {
        let digits = typed.filter(\.isNumber)
        let parts = typed.split(whereSeparator: { ":.,- ".contains($0) }).map(String.init)
        let (h, m): (Int?, Int?) = parts.count == 2 ? (Int(parts[0]), Int(parts[1]))
            : digits.count == 3 || digits.count == 4 ? (Int(digits.dropLast(2)), Int(digits.suffix(2)))
            : digits.count <= 2 ? (Int(digits), 0) : (nil, nil)
        guard let h, let m, (0...23).contains(h), (0...59).contains(m) else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    nonisolated static func kcal(_ rows: [FoodPlanRow]) -> Int { Int(rows.reduce(0) { $0 + $1.kcal }.rounded()) }

    nonisolated static func protein(_ rows: [FoodPlanRow]) -> Int? {
        let p = rows.compactMap(\.proteinG)
        return p.isEmpty ? nil : Int(p.reduce(0, +).rounded())
    }

    /// The rows without what the diary says, to compare a day to a template.
    nonisolated private static func strip(_ rows: [FoodPlanRow]) -> [FoodPlanRow] {
        rows.map { var r = $0; r.eaten = nil; return r }.sorted { $0.time < $1.time }
    }

    // MARK: Demo

    nonisolated static let demoRows: [FoodPlanRow] = [
        .init(time: "08:30", title: "Овсянка, ягоды, яйца", kcal: 540, proteinG: 32, meal: "breakfast", eaten: true),
        .init(time: "13:00", title: "Курица, рис, овощи", kcal: 680, proteinG: 48, meal: "lunch", eaten: true),
        .init(time: "16:30", title: "Творог, банан", kcal: 320, proteinG: 28, meal: "snack", eaten: false),
        .init(time: "19:30", title: "Рыба, картофель, салат", kcal: 560, proteinG: 32, meal: "dinner", eaten: false),
    ]

    nonisolated static let demoWeekend: [FoodPlanRow] = [
        .init(time: "10:00", title: "Сырники, кофе", kcal: 720, proteinG: 30, meal: "breakfast", eaten: nil),
        .init(time: "14:30", title: "Паста с курицей", kcal: 900, proteinG: 45, meal: "lunch", eaten: nil),
        .init(time: "19:30", title: "Стейк, овощи", kcal: 780, proteinG: 55, meal: "dinner", eaten: nil),
    ]
}
