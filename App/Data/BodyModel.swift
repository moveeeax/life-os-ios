import Foundation
import Observation

/// The Body screen: last night's sleep, weight, steps and resting pulse over
/// a week, the readiness to train, the week of workouts and the girths
/// measured by hand.
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET fitness/summary (steps,
/// sleep and resting pulse per day), GET fitness/sleep (last night and its
/// deep sleep), GET fitness/body (weighings), GET fitness/measurements (the
/// tape), GET workout/routines (the plan by weekday), GET workout/sessions
/// (finished sessions), GET workout/sessions/active and GET workout/readiness
/// (raw numbers; the score is this client's formula, not the site's).
@MainActor
@Observable
final class BodyModel {
    /// The steps goal when none is set anywhere.
    nonisolated static let stepsGoal = 8000
    /// The goal of the habit on fitness:steps, when there is one.
    private(set) var stepsHabitGoal: Int?
    /// GET fitness/goals (life-os-cpp feat/ios-small-api): the person's own
    /// steps goal, nil while unset or on a server without the route.
    private(set) var stepsOwnGoal: Int?
    /// The steps goal shown: the person's own, else the habit's, else the default.
    var stepsTarget: Int { Self.stepsTarget(own: stepsOwnGoal, habit: stepsHabitGoal) }

    nonisolated static func stepsTarget(own: Int?, habit: Int?) -> Int { own ?? habit ?? stepsGoal }

    /// PUT fitness/goals {steps}: the person's own goal, or nil to drop it
    /// (the habit's or the default applies again). Straight to the server;
    /// the words of a failure, nil when saved.
    func saveStepsGoal(_ steps: Int?) async -> String? {
        guard !demo else { stepsOwnGoal = steps; return nil }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["steps": steps.map { $0 as Any } ?? NSNull()])
            let echo = try await LifeOS.shared.call("PUT", "fitness/goals", body: body)
            // The echo is read from the primary (life-os-cpp 1.63.0).
            let goals = try Wire.decode(FitnessGoals.self, from: echo)
            stepsOwnGoal = goals.stepsSet ? goals.steps : nil
            link.touched("fitness/goals")
            return nil
        } catch LifeOS.Failure.transport {
            return "Нет сети. Цель сохраняется сразу на сервере."
        } catch let LifeOS.Failure.api(_, code, message) {
            return message.isEmpty ? code : message
        } catch {
            return "Не получилось сохранить цель."
        }
    }

    /// The typed goal: whole steps from 1 000 to 100 000, nil otherwise.
    nonisolated static func stepsGoal(typed: String) -> Int? {
        guard let n = Int(typed.filter(\.isNumber)), (1000...100_000).contains(n) else { return nil }
        return n
    }

    /// The readiness to train, in words.
    struct Readiness: Equatable {
        /// 0–100, only with both sleep and pulse.
        let score: Int?
        /// "можно по плану", "полегче", "лучше отдых", "мало данных".
        let words: String
        /// "сон 7 ч 12 · пульс 58, обычный".
        let caption: String
    }

    /// Today's routine for the "Начать" card.
    struct Routine: Equatable {
        let id: String
        let name: String
        /// "Присед, румынская тяга, выпады", else "3 упражнения".
        let exercises: String
        /// How long it took last time.
        let minutes: Int?
        /// "18:30" when known; the API has no time for a routine.
        var time: String?
    }

    /// A row of "Тренировки".
    struct RoutineRow: Identifiable, Equatable {
        let id: String
        /// "Пн", empty for a routine on no day.
        let day: String
        let name: String
        /// "сегодня, 18:30", "был 4 нояб. · 52 мин".
        let note: String
    }

    /// One girth's latest value.
    struct Measure: Identifiable, Equatable {
        /// The API's key: waist_cm, chest_cm…
        let id: String
        let title: String
        /// "84,0 см".
        let value: String
        /// "28 окт. · −1,5": the day and the change since the girth's
        /// measurement before.
        let note: String
    }

    /// Everything the screen draws, for the week to today.
    struct Snapshot {
        var sleepMinutes: Int?
        var deepMinutes: Int?
        /// Hours, the seven days to today; a day without sleep is 0.
        var sleep7: [Double] = []
        var weight: Double?
        var weightDelta7: Double?
        /// Kilograms, the days with a weighing.
        var weight7: [Double] = []
        var steps: Int?
        /// The seven days to today; a day without data is 0.
        var steps7: [Double] = []
        var pulse: Int?
        /// The days with a resting pulse.
        var pulse7: [Double] = []
        var readiness: Readiness?
        /// The readiness spark: there is no history in the API, so only the
        /// example week has one.
        var readiness7: [Double] = []
        /// Monday to Sunday: a routine on the day.
        var weekPlan: [Bool] = Array(repeating: false, count: 7)
        /// Monday to Sunday: a session finished on the day.
        var weekDone: [Bool] = Array(repeating: false, count: 7)
        /// Today in the week, 0 = Monday.
        var today = 0
        var todayRoutine: Routine?
        var activeSessionId: String?
        var routines: [RoutineRow] = []
        var measures: [Measure] = []
        var lastMeasureDate: String?

        /// The band has sent nothing for the week.
        var bandEmpty: Bool { sleep7.allSatisfy { $0 == 0 } && steps7.allSatisfy { $0 == 0 } }

        /// Nothing at all: no band, no tape, no routines.
        var empty: Bool { bandEmpty && measures.isEmpty && routines.isEmpty }
    }

    private(set) var phase: Phase = .loading
    private(set) var week = Snapshot()

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            week = .demo
            phase = .shown
        }
    }

    func reload() async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let now = Date.now
        let today = Day.string(0, from: now)
        func range(_ back: Int) -> [String: String] { ["from": Day.string(-back, from: now), "to": today] }

        async let summary: [FitnessSummary]? = fetch("fitness/summary", range(6))
        async let sleep: [FitnessSleep]? = fetch("fitness/sleep", range(1))
        async let body: [FitnessBody]? = fetch("fitness/body", range(30))
        async let tape: [TapeMeasurement]? = fetch("fitness/measurements", ["limit": "50"])
        async let routines: [WorkoutRoutine]? = fetch("workout/routines")
        async let sessions: [WorkoutSessionSummary]? = fetch("workout/sessions", ["limit": "20"])
        async let active: WorkoutActive?? = fetch("workout/sessions/active")
        async let readiness: WorkoutReadiness? = fetch("workout/readiness")
        async let habits: [HabitItem]? = fetch("habits", ["tz": Day.zone])
        async let goals: FitnessGoals? = fetch("fitness/goals")
        let (su, sl, bo, ta) = await (summary, sleep, body, tape)
        if let h = await habits { stepsHabitGoal = Self.stepsGoal(h) }
        if let g = await goals { stepsOwnGoal = g.stepsSet ? g.steps : nil }
        let (ro, se, ac, re) = await (routines, sessions, active, readiness)
        guard ticket == self.ticket else { return }

        let nothing = su == nil && sl == nil && bo == nil && ta == nil
            && ro == nil && se == nil && ac == nil && re == nil
        if nothing && phase == .loading && link.offline { return }

        // Tape written while offline waits in the outbox: shown already.
        let taped = Self.withQueued(ta ?? [], effects: link.outbox.effects)
        week = Self.snapshot(summary: su ?? [], sleep: sl ?? [], body: bo ?? [], tape: taped,
                             routines: ro ?? [], sessions: se ?? [], active: (ac ?? nil)?.id,
                             readiness: re, now: now)
        phase = .shown
    }

    /// The goal of the first active habit that counts steps "at least".
    nonisolated static func stepsGoal(_ habits: [HabitItem]) -> Int? {
        habits.first { $0.source == "fitness:steps" && $0.archivedAt == nil && $0.direction != "at_most" }
            .flatMap(\.goal).map { Int($0.rounded()) }
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:]) async -> T? {
        try? await link.get(path, q)
    }

    // MARK: Building the week

    nonisolated static func snapshot(summary: [FitnessSummary], sleep: [FitnessSleep], body: [FitnessBody],
                                     tape: [TapeMeasurement], routines: [WorkoutRoutine],
                                     sessions: [WorkoutSessionSummary], active: String?,
                                     readiness: WorkoutReadiness?, now: Date) -> Snapshot {
        let days = (-6...0).map { Day.string($0, from: now) }
        let today = days[6]
        let byDay = Dictionary(summary.map { ($0.date, $0) }, uniquingKeysWith: { _, b in b })

        var s = Snapshot()
        let night = Self.night(sleep)
        s.sleepMinutes = night?.durationMinutes ?? byDay[today]?.sleepDurationMinutes
        s.deepMinutes = night.flatMap(Self.deep)
        s.sleep7 = days.map { Double(byDay[$0]?.sleepDurationMinutes ?? 0) / 60 }

        s.weight = body.last?.weightKg
        s.weightDelta7 = weightDelta(body, now: now)
        s.weight7 = days.compactMap { d in body.last { localDay($0.timestamp) == d }?.weightKg }

        s.steps = byDay[today]?.steps
        s.steps7 = days.map { Double(byDay[$0]?.steps ?? 0) }

        let pulses = days.compactMap { byDay[$0]?.restingBpm }
        s.pulse = readiness?.restingBpm ?? pulses.last
        s.pulse7 = pulses.map(Double.init)
        s.readiness = readiness.map(Self.readiness)

        s.today = weekdayIndex(now)
        for r in routines {
            if let w = r.weekday, (1...7).contains(w) { s.weekPlan[w - 1] = true }
        }
        let monday = Day.calendar.date(byAdding: .day, value: -s.today, to: Day.calendar.startOfDay(for: now)) ?? now
        let sunday = Day.calendar.date(byAdding: .day, value: 7, to: monday) ?? now
        for x in sessions {
            guard let t = Day.moment(x.startedAt), t >= monday, t < sunday else { continue }
            s.weekDone[weekdayIndex(t)] = true
        }

        /// The newest session of a routine and how long it took.
        func last(_ r: WorkoutRoutine) -> (day: String, minutes: Int?)? {
            guard let x = sessions.filter({ $0.routineId == r.id }).max(by: { $0.startedAt < $1.startedAt }),
                  let t = Day.moment(x.startedAt) else { return nil }
            return (Day.string(0, from: t), minutes(x))
        }
        func ago(_ l: (day: String, minutes: Int?)) -> String {
            let when = Words.dayLabel(l.day, today: today)
            return "был " + when + (l.minutes.map { " · \($0) мин" } ?? "")
        }

        if let r = routines.first(where: { $0.weekday == s.today + 1 }) {
            s.todayRoutine = Routine(id: r.id, name: r.name, exercises: exercises(r.exerciseCount),
                                     minutes: last(r)?.minutes)
        }
        s.activeSessionId = active
        s.routines = routines.map { r in
            let day = r.weekday.flatMap { (1...7).contains($0) ? weekdays[$0 - 1] : nil } ?? ""
            let l = last(r)
            let note: String
            if let l, l.day == today { note = ago(l) }
            else if r.weekday == s.today + 1 { note = "сегодня" }
            else if let l { note = ago(l) }
            else { note = r.weekday == nil ? "без дня" : "еще не было" }
            return RoutineRow(id: r.id, day: day, name: r.name, note: note)
        }

        s.measures = measures(tape)
        s.lastMeasureDate = tape.map(\.date).max()
        return s
    }

    nonisolated static let weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    /// 0 = Monday … 6 = Sunday, in local time.
    nonisolated static func weekdayIndex(_ date: Date) -> Int {
        (Day.calendar.component(.weekday, from: date) + 5) % 7
    }

    /// Last night: the latest sleep that is not a nap.
    nonisolated static func night(_ rows: [FitnessSleep]) -> FitnessSleep? {
        rows.last { !$0.isNap }
    }

    /// The deep stages of a sleep, nil when the band gave none.
    nonisolated static func deep(_ s: FitnessSleep) -> Int? {
        let deep = s.stages.filter { $0.stage == "deep" }
        return deep.isEmpty ? nil : deep.reduce(0) { $0 + $1.minutes }
    }

    /// The latest weight minus the one nearest to seven days before `now`;
    /// nil with fewer than two weighings.
    nonisolated static func weightDelta(_ rows: [FitnessBody], now: Date) -> Double? {
        guard let latest = rows.last, rows.count > 1 else { return nil }
        let target = now.addingTimeInterval(-7 * 86_400)
        let before = rows.dropLast().compactMap { r in Day.moment(r.timestamp).map { (r, $0) } }
            .min { abs($0.1.timeIntervalSince(target)) < abs($1.1.timeIntervalSince(target)) }
        return before.map { latest.weightKg - $0.0.weightKg }
    }

    /// The readiness of the plan: sleep gives 0–60 points against the
    /// 30-day average (7 h 30 without one), the resting pulse 0–40, losing 4
    /// a beat above its average. A score needs both.
    nonisolated static func readiness(_ r: WorkoutReadiness) -> Readiness {
        var score: Int?
        if let sleep = r.sleepMinutes, let bpm = r.restingBpm {
            let s = 60 * min(1, Double(sleep) / Double(r.sleepMinutesAvg30d ?? 450))
            let p = r.restingBpmAvg30d.map { Double(max(0, 40 - 4 * max(0, bpm - $0))) } ?? 40
            score = Int((s + p).rounded())
        }
        let words = switch score {
        case .some(70...): "можно по плану"
        case .some(50..<70): "полегче"
        case .some: "лучше отдых"
        case nil: "мало данных"
        }
        var parts: [String] = []
        if let sleep = r.sleepMinutes { parts.append("сон " + Words.duration(sleep)) }
        if let bpm = r.restingBpm {
            let usual = r.restingBpmAvg30d.map { bpm <= $0 + 2 ? ", обычный" : ", выше обычного" } ?? ""
            parts.append("пульс \(bpm)" + usual)
        }
        return Readiness(score: score, words: words, caption: parts.joined(separator: " · "))
    }

    /// The served measurements with those still in the outbox
    /// (`Effect.measurement`) as rows of their day, so the list shows them.
    nonisolated static func withQueued(_ tape: [TapeMeasurement], effects: [Effect]) -> [TapeMeasurement] {
        let queued = effects.enumerated().compactMap { i, e -> TapeMeasurement? in
            guard case let .measurement(date, v) = e else { return nil }
            return TapeMeasurement(id: "queued-\(i)", date: date, waistCm: v["waist_cm"], chestCm: v["chest_cm"],
                                   hipsCm: v["hips_cm"], neckCm: v["neck_cm"], armCm: v["arm_cm"],
                                   thighCm: v["thigh_cm"])
        }
        // Newest first, like the served list: a queued row is newer than a
        // served one of the same day, and `measures` keeps that order on ties.
        return queued.reversed() + tape
    }

    /// Each girth's latest value, in the order of the tape form, with the
    /// change since the girth was measured before. Rows come newest first.
    nonisolated static func measures(_ rows: [TapeMeasurement]) -> [Measure] {
        // By date, newest first; rows of one day keep the order they came in.
        let rows = rows.enumerated().sorted { ($0.element.date, $1.offset) > ($1.element.date, $0.offset) }
            .map(\.element)
        let girths: [(String, String, KeyPath<TapeMeasurement, Double?>)] = [
            ("waist_cm", "Талия", \.waistCm), ("chest_cm", "Грудь", \.chestCm), ("hips_cm", "Бедра", \.hipsCm),
            ("neck_cm", "Шея", \.neckCm), ("arm_cm", "Рука", \.armCm), ("thigh_cm", "Бедро", \.thighCm),
        ]
        return girths.compactMap { key, title, path in
            let seen = rows.compactMap { r in r[keyPath: path].map { (r.date, $0) } }
            guard let (date, value) = seen.first else { return nil }
            var note = Words.dayLabel(date)
            if seen.count > 1 {
                let d = value - seen[1].1
                if abs(d) >= 0.05 { note += " · " + (d < 0 ? "\u{2212}" : "+") + Num.dec(abs(d), 1) }
            }
            return Measure(id: key, title: title, value: Num.dec(value, 1) + " см", note: note)
        }
    }

    nonisolated private static func exercises(_ n: Int) -> String {
        Words.plural(n, "упражнение", "упражнения", "упражнений")
    }

    nonisolated private static func minutes(_ x: WorkoutSessionSummary) -> Int? {
        guard let a = Day.moment(x.startedAt), let b = Day.moment(x.finishedAt) else { return nil }
        return Int((b.timeIntervalSince(a) / 60).rounded())
    }

    nonisolated private static func localDay(_ moment: String) -> String? {
        Day.moment(moment).map { Day.string(0, from: $0) }
    }
}

extension BodyModel.Snapshot {
    /// The week the design was drawn on: Monday, 9 November, in Almaty.
    /// Shown with the -demo launch argument (tools/shots.sh).
    static let demo: Self = {
        typealias M = BodyModel.Measure
        return Self(
            sleepMinutes: 432, deepMinutes: 98,
            sleep7: [6.5, 7.1, 5.9, 7.4, 6.8, 7.9, 7.2],
            weight: 81.4, weightDelta7: -1.0,
            weight7: [82.4, 82.1, 82.3, 81.8, 81.9, 81.6, 81.4],
            steps: 3900, steps7: [6200, 9100, 4300, 11200, 8700, 7600, 3900],
            pulse: 58, pulse7: [61, 60, 62, 59, 58, 59, 58],
            readiness: .init(score: 72, words: "можно по плану", caption: "сон 7 ч 12 · пульс 58, обычный"),
            readiness7: [60, 66, 58, 70, 74, 69, 72],
            weekPlan: [true, false, true, false, true, false, true],
            weekDone: Array(repeating: false, count: 7),
            today: 0,
            todayRoutine: .init(id: "legs", name: "Ноги", exercises: "Присед, румынская тяга, выпады",
                                minutes: 55, time: "18:30"),
            routines: [
                .init(id: "legs", day: "Пн", name: "Ноги", note: "сегодня, 18:30"),
                .init(id: "back", day: "Ср", name: "Спина и бицепс", note: "был 4 нояб. · 52 мин"),
                .init(id: "chest", day: "Пт", name: "Грудь и плечи", note: "был 6 нояб. · 48 мин"),
                .init(id: "cardio", day: "Вс", name: "Кардио 30 мин", note: "был 8 нояб."),
            ],
            measures: [
                M(id: "waist_cm", title: "Талия", value: "84,0 см", note: "28 окт. · −1,5"),
                M(id: "chest_cm", title: "Грудь", value: "102 см", note: "28 окт."),
                M(id: "hips_cm", title: "Бедра", value: "98 см", note: "28 окт."),
                M(id: "neck_cm", title: "Шея", value: "39 см", note: "12 окт."),
                M(id: "arm_cm", title: "Рука", value: "35,5 см", note: "12 окт."),
            ],
            lastMeasureDate: "2026-10-28")
    }()
}
