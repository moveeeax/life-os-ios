import SwiftUI

/// What a screen model has to show. `Shell.load` turns it, with the network
/// state, into the screen's `Load`.
enum Phase: Equatable {
    /// Nothing to show yet: the first answers have not come.
    case loading
    /// Data, or nothing there (`empty` decides which block a screen draws).
    case shown
}

/// The Today screen: the numbers of the day, its ribbon, what comes next and
/// the habits, for the day the pills pick.
///
/// Sources (life-os-cpp/docs/openapi.yaml): kcal and protein with their
/// targets from GET food/day (its entries also mark the meals on the ribbon);
/// spent today per currency, sleep and resting pulse from GET today (the
/// same numbers GET money/reports/period and GET fitness/summary give, in one
/// call); the ribbon and the meetings from GET now/day; the tasks of the day
/// from GET tasks/agenda; the habits from GET habits/days; the header from
/// GET now/weather.
@MainActor
@Observable
final class TodayModel {
    struct Spend: Equatable {
        let currency: String
        let amount: Double
        /// Median monthly spend of the three months before, in this currency.
        let median3: Double?
    }

    struct Next: Identifiable, Equatable {
        let id: String
        let time: String
        let title: String
        let kind: String
        /// Ani has something to say about it (honey dot). Nothing sets it from
        /// the API yet: the source of Ani's lines is an open question.
        var ani = false
    }

    struct Habit: Identifiable, Equatable {
        let id: String
        let title: String
        var done: Bool
        var manual: Bool
        /// Counted: the day is done when the sum reaches it.
        let target: Double?
        var value: Double?
        let unit: String
        /// A source (steps, sleep...) ticks the day; a tap does nothing.
        let auto: Bool
        /// Weekly: done days this week of per_week.
        var week: (Int, Int)?

        /// "5/8" for a counted or weekly habit.
        var count: String? {
            if let target { return "\(Num.trim(value ?? 0))/\(Num.trim(target))" }
            if let week { return "\(week.0)/\(week.1)" }
            return nil
        }

        /// What one tap adds to a counted habit: a glass for water in ml,
        /// else one.
        var step: Double { ["мл", "ml"].contains(unit.lowercased()) ? 250 : 1 }

        static func == (a: Habit, b: Habit) -> Bool {
            a.id == b.id && a.done == b.done && a.value == b.value && a.manual == b.manual
        }
    }

    /// A row of the sections menu: a section without a tab, opened in the app.
    struct Section: Identifiable, Equatable {
        let place: Place
        let note: String
        var id: Place { place }
        var title: String { place.title }
    }

    /// The week pill: Monday to Sunday of this week.
    struct Week {
        /// Averages over the days with entries.
        var kcalPerDay: Double?
        var kcalTarget: Int?
        var proteinPerDay: Double?
        var proteinTarget: Int?
        /// The week per currency, against the median of the three weeks before.
        var spent: [Spend] = []
        /// Over the nights the band saw.
        var sleepAvgMinutes: Int?
        /// "3/7" for a daily habit, "2/3" for a weekly one.
        var habits: [Habit] = []
    }

    /// Everything the screen draws, for one day.
    struct Snapshot {
        var kcal: Double?
        var kcalTarget: Int?
        var protein: Double?
        var proteinTarget: Int?
        var foodEntries = 0
        var spent: [Spend] = []
        var sleepMinutes: Int?
        var pulse: Int?
        var ribbon: [DayRibbon.Span] = []
        var now: Double = 15
        var next: [Next] = []
        var habits: [Habit] = []
        var habitsDone: Int?
        var habitsTotal: Int?
        var weather: String?
        /// The sections menu, from GET today; the rows without notes until it comes.
        var sections: [Section] = TodayModel.sections(nil)
        /// Tasks past their day, from GET today; 0 on another day.
        var late = 0

        /// Nothing written yet and nothing ahead: the "Утро чистое" block.
        var empty: Bool { foodEntries == 0 && spent.allSatisfy { $0.amount == 0 } && next.isEmpty }
    }

    private(set) var phase: Phase = .loading
    private(set) var day = Snapshot()
    /// 0 yesterday, 1 today, 2 tomorrow, 3 the week.
    private(set) var pill = 1
    /// The week pill's numbers; nil until it has been opened.
    private(set) var week: Week?
    /// The signed-in user's email, from GET auth/me.
    private(set) var email: String?

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()
    /// The habits as the server gave them, before the outbox is laid over.
    private var served: [HabitDays] = []
    private var servedDate = ""

    init(demo: Bool) {
        self.demo = demo
        if demo {
            day = .demo
            email = "michael@tarassov.me"
            phase = .shown
        }
    }

    var offset: Int { pill == 0 ? -1 : pill == 2 ? 1 : 0 }
    var date: String { Day.string(offset) }

    /// The pills: yesterday, the date of today, tomorrow, the week.
    var pills: [String] { ["Вчера", demo ? "Пн, 9 нояб." : Day.label(), "Завтра", "Неделя"] }

    func show(_ pill: Int) async {
        guard pill != self.pill else { return }
        self.pill = pill
        await reload()
    }

    func reload() async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let date = self.date, offset = self.offset
        let q = ["date": date, "tz": Day.zone]

        async let digest: TodayDigest? = fetch("today", q)
        async let food: FoodDay? = fetch("food/day", q)
        async let ribbon: NowDay? = fetch("now/day", q)
        async let agenda: TaskAgenda? = fetch("tasks/agenda", q)
        async let habits: [HabitDays]? = fetch("habits/days", ["from": date, "to": date, "tz": Day.zone])
        async let weather: NowWeather?? = fetch("now/weather")
        async let week: Week? = pill == 3 ? await loadWeek() : nil
        async let me: Me? = email == nil ? try? LifeOS.shared.me() : nil
        let (d, f, r, a, h, w) = await (digest, food, ribbon, agenda, habits, weather)
        let (wk, m) = await (week, me)
        // Asked after the day came: a write the day already holds is not laid over it again.
        await link.outbox.checkApplied()
        guard ticket == self.ticket else { return }
        if let m { email = m.user.email }
        if let wk { self.week = wk }

        let nothing = d == nil && f == nil && r == nil && a == nil && h == nil
        if nothing && phase == .loading && link.offline { return }

        var s = Snapshot()
        if let f {
            s.kcal = f.totals.kcal
            s.protein = f.totals.proteinG
            s.kcalTarget = f.targets?.kcal
            s.proteinTarget = f.targets?.proteinG
            // Food still in the outbox counts already, as it does on Food.
            for case let .foodEntry(d, _, _, kcal, protein, _, _) in link.outbox.effects where d == date {
                s.kcal = (s.kcal ?? 0) + kcal
                s.protein = (s.protein ?? 0) + protein
            }
            s.foodEntries = f.totals.entries
        }
        if let money = d?.money {
            s.spent = money.currencies.map { Spend(currency: $0.currency, amount: $0.today, median3: $0.median3) }
        }
        s.sleepMinutes = d?.health?.sleepMinutes
        s.pulse = d?.health?.restingBpm
        s.habitsDone = d?.habits?.done
        s.habitsTotal = d?.habits?.total
        s.now = offset < 0 ? 23 : offset > 0 ? 6 : Day.hour(.now)
        s.ribbon = Self.ribbon(r, meals: f?.meals.all ?? [], now: .now)
        s.next = Self.next(r, agenda: a, date: date, today: offset == 0)
        s.weather = w.flatMap { $0 }.map(Words.weather)
        s.sections = Self.menu(d, offset: offset, previous: day.sections)
        s.late = offset == 0 ? d?.tasks?.lateCount ?? day.late : 0
        served = h ?? []
        servedDate = date
        s.habits = habitTiles()

        day = s
        phase = .shown
    }

    /// One tap on a habit: a counted one adds a step, a plain one is ticked
    /// or unticked by hand. Shown at once; the write waits in the outbox.
    func tap(_ habit: Habit) {
        guard !demo, !habit.auto, let i = day.habits.firstIndex(where: { $0.id == habit.id }) else { return }
        let date = servedDate
        let path = "habits/\(habit.id)/checks/\(date)"
        let q = ["tz": Day.zone]
        let write: Write
        if habit.target != nil {
            write = Write("POST", path + "/add", query: q, json: ["value": habit.step],
                          effect: .habitAdd(habit: habit.id, date: date, value: habit.step))
        } else if habit.done && habit.manual {
            write = Write("DELETE", path, effect: .habitCheck(habit: habit.id, date: date, on: false))
        } else if !habit.done {
            write = Write("PUT", path, query: q, json: [:], effect: .habitCheck(habit: habit.id, date: date, on: true))
        } else {
            return
        }
        link.outbox.send(write)
        let before = day.habits[i]
        day.habits = habitTiles()
        if let done = day.habitsDone, before.done != day.habits[i].done {
            day.habitsDone = done + (day.habits[i].done ? 1 : -1)
        }
    }

    // MARK: Building the day

    /// Monday to Sunday of this week: food, money, the band and the habits;
    /// nil when none of them answered, so the week shown before stays.
    private func loadWeek() async -> Week? {
        let i = BodyModel.weekdayIndex(.now)
        let monday = Day.string(-i), sunday = Day.string(6 - i)
        async let f: FoodWeek? = fetch("food/week", ["from": monday, "tz": Day.zone])
        async let m: MoneyReport? = fetch("money/reports/period", ["kind": "week", "date": Day.string(), "tz": Day.zone])
        async let s: [FitnessSummary]? = fetch("fitness/summary", ["from": monday, "to": sunday])
        async let h: [HabitDays]? = fetch("habits/days", ["from": monday, "to": sunday, "tz": Day.zone])
        let (fw, mr, fs, hd) = await (f, m, s, h)
        if fw == nil && mr == nil && fs == nil && hd == nil { return nil }
        return Self.week(fw, mr, fs, hd, previous: week)
    }

    /// The menu is about today: a digest of another day (the pills ask GET
    /// today for their date) or no digest leaves the rows as they were.
    nonisolated static func menu(_ d: TodayDigest?, offset: Int, previous: [Section]) -> [Section] {
        guard offset == 0, let d else { return previous }
        return sections(d)
    }

    /// The week from its four answers; a missing answer keeps its part of
    /// the week shown before (none before: its numbers stay out).
    nonisolated static func week(_ f: FoodWeek?, _ m: MoneyReport?, _ s: [FitnessSummary]?,
                                 _ h: [HabitDays]?, previous: Week? = nil) -> Week {
        var w = Week()
        if f == nil, let p = previous {
            w.kcalPerDay = p.kcalPerDay; w.proteinPerDay = p.proteinPerDay
            w.kcalTarget = p.kcalTarget; w.proteinTarget = p.proteinTarget
        }
        if m == nil, let p = previous { w.spent = p.spent }
        if s == nil, let p = previous { w.sleepAvgMinutes = p.sleepAvgMinutes }
        if h == nil, let p = previous { w.habits = p.habits }
        if let f {
            let days = f.days.filter { $0.entries > 0 }
            if !days.isEmpty {
                w.kcalPerDay = days.map(\.kcal).reduce(0, +) / Double(days.count)
                w.proteinPerDay = days.map(\.proteinG).reduce(0, +) / Double(days.count)
            }
            w.kcalTarget = f.targets?.kcal
            w.proteinTarget = f.targets?.proteinG
        }
        if let m {
            w.spent = m.blocks.map { Spend(currency: $0.currency, amount: $0.expense, median3: $0.median3Expense) }
        }
        let nights = (s ?? []).compactMap(\.sleepDurationMinutes)
        if !nights.isEmpty {
            w.sleepAvgMinutes = Int((Double(nights.reduce(0, +)) / Double(nights.count)).rounded())
        }
        guard let h else { return w }
        w.habits = h.map { x in
            let count: (Int, Int)
            if x.schedule == "weekly", let per = x.perWeek {
                count = (x.weekDone ?? 0, per)
            } else {
                count = (x.days.filter(\.done).count, 7)
            }
            return Habit(id: x.id, title: x.name, done: count.0 >= count.1, manual: false, target: nil,
                         value: nil, unit: x.unit, auto: x.source != "manual", week: count)
        }
        return w
    }

    /// The sections menu from GET today: tasks (with the inbox), goals, trips
    /// and notes.
    /// A section the digest leaves out keeps its row with an empty note.
    nonisolated static func sections(_ d: TodayDigest?) -> [Section] {
        var tasks = ""
        if let t = d?.tasks {
            var parts = ["\(t.today.filter { $0.status != "done" }.count) на сегодня"]
            if t.lateCount > 0 {
                parts.append(Words.plural(t.lateCount, "просрочена", "просрочены", "просрочено"))
            }
            if t.inboxCount > 0 { parts.append("входящих \(t.inboxCount)") }
            tasks = parts.joined(separator: ", ")
        }
        var goals = "", travel = ""
        if let g = d?.goals?.first {
            goals = g.progress.map { "\(g.title): \(Int(($0 * 100).rounded()))%" } ?? g.title
        }
        if let trip = d?.travel?.nextTrip {
            travel = trip.daysTo > 0
                ? "\(trip.name) через " + Words.plural(trip.daysTo, "день", "дня", "дней")
                : "\(trip.name): сейчас"
        }
        return [Section(place: .tasks, note: tasks), Section(place: .goals, note: goals),
                Section(place: .projects, note: ""), Section(place: .learning, note: ""),
                Section(place: .github, note: ""),
                Section(place: .travel, note: travel), Section(place: .freelance, note: ""),
                Section(place: .medical, note: ""),
                Section(place: .notes, note: "")]
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:]) async -> T? {
        try? await link.get(path, q)
    }

    /// The served habits with the writes still in the outbox laid over them.
    private func habitTiles() -> [Habit] {
        var tiles = served.map { h -> Habit in
            let d = h.days.first { $0.date == servedDate }
            let week = h.schedule == "weekly" ? h.perWeek.map { (h.weekDone ?? 0, $0) } : nil
            return Habit(id: h.id, title: h.name, done: d?.done ?? false, manual: d?.manual ?? false,
                         target: h.target, value: d?.value, unit: h.unit, auto: h.source != "manual", week: week)
        }
        for effect in link.outbox.effects {
            switch effect {
            case let .habitCheck(id, date, on) where date == servedDate:
                guard let i = tiles.firstIndex(where: { $0.id == id }) else { continue }
                tiles[i].done = on
                tiles[i].manual = on
            case let .habitAdd(id, date, value) where date == servedDate:
                guard let i = tiles.firstIndex(where: { $0.id == id }) else { continue }
                let sum = (tiles[i].value ?? 0) + value
                tiles[i].value = sum
                tiles[i].manual = true
                if let t = tiles[i].target { tiles[i].done = sum >= t }
            default:
                continue
            }
        }
        return tiles
    }

    /// Focus and meetings in ink, workouts in the body's color, meals in
    /// food's (a meal is a short mark at the time it was written).
    private static func ribbon(_ r: NowDay?, meals: [FoodDay.Entry], now: Date) -> [DayRibbon.Span] {
        var spans: [DayRibbon.Span] = []
        func add(_ from: String?, _ to: String?, _ tint: Color) {
            guard let a = Day.moment(from) else { return }
            let b = Day.moment(to) ?? now
            spans.append(.init(from: Day.hour(a), to: Day.hour(max(a, b)), tint: tint))
        }
        for e in r?.events ?? [] where !e.allDay { add(e.start, e.end, Palette.ink2) }
        for f in r?.focus ?? [] { add(f.start, f.end, Palette.ink) }
        for w in r?.workouts ?? [] { add(w.start, w.end, Palette.body) }
        var marked: [Double] = []
        for m in meals {
            guard let at = Day.moment(m.loggedAt) else { continue }
            let h = Day.hour(at)
            // Entries of one meal written together make one mark.
            if marked.contains(where: { abs($0 - h) < 0.5 }) { continue }
            marked.append(h)
            spans.append(.init(from: h, to: h + 0.35, tint: Palette.food))
        }
        return spans.sorted { $0.from < $1.from }
    }

    /// Meetings and tasks of the day by time; on today, what has ended is gone.
    private static func next(_ r: NowDay?, agenda: TaskAgenda?, date: String, today: Bool) -> [Next] {
        var timed: [(Double, Next)] = []
        var untimed: [Next] = []
        for e in r?.events ?? [] {
            if e.allDay {
                // A stay booked twice (two calendars) is one line.
                if !untimed.contains(where: { $0.kind == "весь день" && $0.title == e.title }) {
                    untimed.append(.init(id: e.id, time: "—", title: e.title, kind: "весь день"))
                }
                continue
            }
            guard let start = Day.moment(e.start) else { continue }
            if today, let end = Day.moment(e.end), end < .now { continue }
            timed.append((Day.hour(start), .init(id: e.id, time: Day.clock(start), title: e.title, kind: "встреча")))
        }
        for t in agenda?.soon ?? [] where t.due == date && t.status != "done" {
            if let time = t.dueTime {
                let parts = time.split(separator: ":").compactMap { Double($0) }
                let h = (parts.first ?? 0) + (parts.count > 1 ? parts[1] / 60 : 0)
                timed.append((h, .init(id: t.id, time: Day.clock(time), title: t.title, kind: "задача")))
            } else {
                untimed.append(.init(id: t.id, time: "—", title: t.title, kind: "задача"))
            }
        }
        return Array((timed.sorted { $0.0 < $1.0 }.map(\.1) + untimed).prefix(6))
    }
}

extension TodayModel.Snapshot {
    /// The day the design was drawn on: Monday, 9 November, in Almaty.
    /// Shown with the -demo launch argument (tools/shots.sh).
    static let demo = Self(
        kcal: 1240, kcalTarget: 2000, protein: 58, proteinTarget: 120, foodEntries: 5,
        // 8 400 of a 840 000 median month (28 000 a day) draws 0.3.
        spent: [.init(currency: "KZT", amount: 8400, median3: 840_000)],
        sleepMinutes: 432, pulse: 58,
        ribbon: [
            .init(from: 7.5, to: 8.5, tint: Palette.body),
            .init(from: 8.6, to: 8.9, tint: Palette.food),
            .init(from: 10, to: 12.5, tint: Palette.ink),
            .init(from: 13.2, to: 13.6, tint: Palette.food),
            .init(from: 15, to: 15.75, tint: Palette.honey),
            .init(from: 18.5, to: 19.7, tint: Palette.body),
        ],
        now: 14.3,
        next: [
            .init(id: "1", time: "15:00", title: "Созвон с клиентом", kind: "встреча", ani: true),
            .init(id: "2", time: "18:00", title: "Отправить счет", kind: "задача"),
            .init(id: "3", time: "18:30", title: "Ноги", kind: "по программе"),
            .init(id: "4", time: "21:00", title: "Чтение, 20 минут", kind: "привычка"),
        ],
        habits: [
            .init(id: "1", title: "Вода", done: false, manual: false, target: 8, value: 5, unit: "", auto: false),
            .init(id: "2", title: "Растяжка", done: true, manual: true, target: nil, value: nil, unit: "", auto: false),
            .init(id: "3", title: "Чтение", done: false, manual: false, target: nil, value: nil, unit: "", auto: false),
            .init(id: "4", title: "Без сахара", done: true, manual: true, target: nil, value: nil, unit: "", auto: false),
        ],
        habitsDone: 2, habitsTotal: 4,
        weather: "\u{2212}2°, ясно",
        sections: [
            .init(place: .tasks, note: "3 на сегодня, 1 просрочена, входящих 5"),
            .init(place: .goals, note: "AWS Solutions Architect: 64%"),
            .init(place: .projects, note: ""),
            .init(place: .learning, note: ""),
            .init(place: .github, note: ""),
            .init(place: .travel, note: "Тбилиси через 18 дней"),
            .init(place: .freelance, note: ""),
            .init(place: .medical, note: ""),
            .init(place: .notes, note: ""),
        ],
        late: 1)

}
