import Foundation

/// Something Ani has to say: the knob turns honey while there is one, and
/// the section of `tab` shows it as her line. `kind` is what its action
/// opens in the input sheet.
struct Cue: Identifiable, Equatable {
    let id: String
    let tab: Tab
    let text: String
    let action: String?
    let kind: Kind?
    /// It came from GET ani/cues: sending it away tells the server too.
    var server = false
}

/// A cue as GET ani/cues gives it (life-os-cpp feat/ani-cues, schema AniCue).
struct AniCueWire: Decodable, Sendable, Equatable {
    struct Action: Decodable, Sendable, Equatable {
        let label: String
        /// food, spend, task, water, measure or set: what the button opens.
        let kind: String
    }
    let id: String
    /// today, food, body or money.
    let screen: String
    let text: String
    let action: Action?
}

/// Ani's cues: from the server (GET ani/cues) when it has them, else by the
/// same rules here over the snapshots already loaded.
///
/// A snapshot that has not come is nil and its rules stay quiet. The rules
/// take the moment as `now` and never read the clock themselves.
enum AniCues {
    /// The rules in order: a meeting soon without lunch, a meal not written
    /// by its time, a short night, the tape not used for over 10 days, a
    /// category over its budget.
    nonisolated static func cues(today: TodayModel.Snapshot, food: FoodModel.Snapshot?,
                                 body: BodyModel.Snapshot?, money: MoneyModel.Snapshot?, now: Date) -> [Cue] {
        var out: [Cue] = []
        let cal = Day.calendar
        let minute = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)

        // 1. A meeting in 15–60 minutes, lunch time, lunch not written.
        if let food, !logged(food, "lunch"), (11 * 60..<16 * 60).contains(minute) {
            let soon = today.next.filter { $0.kind == "встреча" }
                .compactMap { n in minutes(to: n.time, from: now) }
                .first { (15...60).contains($0) }
            if let soon {
                out.append(Cue(id: "meeting-soon", tab: .today, text: "Через \(soon) минут созвон. Пообедаем до него?",
                               action: "Обед", kind: .food))
            }
        }

        // 2. The latest meal whose time has passed, when nothing is written
        // for it; an earlier one skipped is not brought up once a later is in.
        if let food {
            let due: [(key: String, after: Int)] = [("dinner", 20 * 60), ("lunch", 13 * 60 + 30), ("breakfast", 10 * 60 + 30)]
            if let missed = due.first(where: { minute >= $0.after }), !logged(food, missed.key) {
                let title = FoodModel.order.first { $0.key == missed.key }?.title ?? missed.key
                out.append(Cue(id: "meal-missing-\(missed.key)", tab: .food, text: "\(title) еще не записан. Запишем?",
                               action: title, kind: .food))
            }
        }

        // 3. A night under six hours.
        if let sleep = body?.sleepMinutes ?? today.sleepMinutes, sleep < 360 {
            out.append(Cue(id: "sleep-short", tab: .body,
                           text: "Сон \(Words.duration(sleep)). Сегодня полегче: без тяжелых подходов?",
                           action: nil, kind: nil))
        }

        // 4. The tape: over 10 days since the last measurement, or none yet.
        if let body {
            if let last = body.lastMeasureDate {
                if let days = days(since: last, to: now), days > 10 {
                    out.append(Cue(id: "measure-stale", tab: .body,
                                   text: "Талию не мерили \(Words.plural(days, "день", "дня", "дней")). Сделаем сегодня?",
                                   action: "Замер", kind: .measure))
                }
            } else {
                out.append(Cue(id: "measure-stale", tab: .body, text: "Замеров еще нет. Сделаем первый?",
                               action: "Замер", kind: .measure))
            }
        }

        // 5. The first category over its budget, in its own currency.
        if let c = money?.budgets.first(where: { c in c.budget.map { c.spent > $0 } ?? false }), let b = c.budget {
            let over = Num.int(Int((c.spent - b).rounded())) + " " + Words.currency(c.currency)
            out.append(Cue(id: "budget-over", tab: .money, text: "«\(c.title)» уже на \(over) выше бюджета.",
                           action: nil, kind: nil))
        }
        return out
    }

    /// The server's cues as the screens show them; a screen or a button kind
    /// this app does not know is left out (the line stays, without its button).
    nonisolated static func server(_ list: [AniCueWire]) -> [Cue] {
        list.compactMap { c in
            let tab: Tab? = switch c.screen {
            case "today": .today
            case "food": .food
            case "body": .body
            case "money": .money
            default: nil
            }
            guard let tab else { return nil }
            let kind: Kind? = switch c.action?.kind {
            case "food": .food
            case "spend": .spend
            case "task": .task
            case "water": .water
            case "measure": .measure
            case "set": .set
            default: nil
            }
            return Cue(id: c.id, tab: tab, text: c.text, action: kind == nil ? nil : c.action?.label, kind: kind,
                       server: true)
        }
    }

    /// The design's lines for the example day (-demo 1): all four with
    /// -wants 1; without it only the budgets' line, which the design shows
    /// regardless of the knob.
    nonisolated static func demo(wants: Bool) -> [Cue] {
        let money = Cue(id: "budget-over", tab: .money,
                        text: "Кафе уже на 3 800 ₸ выше бюджета, а месяц прошел на треть.", action: nil, kind: nil)
        guard wants else { return [money] }
        return [
            Cue(id: "meeting-soon", tab: .today, text: "Через 40 минут созвон. Пообедаем до него?",
                action: "Обед", kind: .food),
            Cue(id: "plan-snack", tab: .food, text: "По плану перекус в 16:30: творог и банан. Записать как есть?",
                action: "Да", kind: nil),
            Cue(id: "measure-stale", tab: .body, text: "Талию не мерили 12 дней. Сделаем сегодня?",
                action: "Замер", kind: .measure),
            money,
        ]
    }

    /// What the swipe on the knob sends away: the cue of the tab in front,
    /// else the first.
    nonisolated static func dismissTarget(_ cues: [Cue], tab: Tab) -> Cue? {
        cues.first { $0.tab == tab } ?? cues.first
    }

    /// Today's snapshot for the rules: the day shown when the pills are on
    /// today, else the last today seen (none yet: an empty day).
    nonisolated static func today(offset: Int, shown: TodayModel.Snapshot,
                                  last: TodayModel.Snapshot?) -> TodayModel.Snapshot {
        offset == 0 ? shown : last ?? TodayModel.Snapshot()
    }

    /// Something is written for the meal: a time, calories or a name.
    private nonisolated static func logged(_ food: FoodModel.Snapshot, _ key: String) -> Bool {
        guard let m = food.meals.first(where: { $0.id == key }) else { return false }
        return m.time != nil || m.kcal != nil || !m.names.isEmpty
    }

    /// Minutes from `now` to "15:00" ("9:30") of the same day; nil for "—".
    private nonisolated static func minutes(to hhmm: String, from now: Date) -> Int? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2,
              let at = Day.calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: now) else { return nil }
        return Int((at.timeIntervalSince(now) / 60).rounded())
    }

    /// Whole local days from a YYYY-MM-DD day to the day of `now`.
    private nonisolated static func days(since yyyymmdd: String, to now: Date) -> Int? {
        let f = DateFormatter()
        f.calendar = Day.calendar
        f.timeZone = .current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let day = f.date(from: yyyymmdd) else { return nil }
        let cal = Day.calendar
        return cal.dateComponents([.day], from: cal.startOfDay(for: day), to: cal.startOfDay(for: now)).day
    }
}
