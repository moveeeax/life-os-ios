import SwiftUI

/// A tab's page: the header, an optional row of pills, then the content, with
/// room at the bottom for the bar.
struct Page<Content: View>: View {
    @Environment(Shell.self) private var shell
    let title: String
    var note: String?
    var mood: AniMood = .fine
    /// A section over a tab: the header's back closes it.
    var back: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                ScreenHeader(title: title, note: note, mood: mood, wants: shell.aniWants, back: back) { shell.ani = true }
                if shell.load == .offline || (shell.load == .loading && shell.offline) {
                    OfflineStrip(queued: shell.queued) { shell.retry() }
                }
                if let reason = shell.refused {
                    RefusedStrip(reason: reason) { withAnimation(.snappy) { shell.dismissRefused() } }
                }
                content
            }
            .padding(.horizontal, Space.edge)
            .padding(.top, Space.s)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .refreshable { await shell.pull() }
        .background(Palette.fog)
    }
}

struct TodayScreen: View {
    @Environment(Shell.self) private var shell
    @State private var day = 1

    private var model: TodayModel { shell.today }
    private var d: TodayModel.Snapshot { shell.today.day }

    var body: some View {
        Page(title: "Сегодня", note: d.weather, mood: shell.mood) {
            Pills(items: model.pills, selected: $day)
                .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                    withAnimation(.snappy) {
                        day = min(3, max(0, day + (v.translation.width < 0 ? 1 : -1)))
                    }
                })

            switch shell.load {
            case .loading: loading
            case .empty where day != 3: empty
            case .ready, .offline, .empty: if day == 3 { week } else { ready }
            }
        }
        .task(id: day) {
            await model.show(day)
            // Back on today: the cues from today's day again.
            if day == 1 { shell.updateCues() }
        }
    }

    // MARK: Ready

    @ViewBuilder private var ready: some View {
        Ledger {
            if let kcal = d.kcal {
                Figure(value: Num.int(Int(kcal.rounded())), unit: d.kcalTarget.map { "/ " + Num.int($0) },
                       caption: "ккал", progress: share(kcal, d.kcalTarget), tint: Palette.food)
            }
            if let protein = d.protein {
                Figure(value: Num.int(Int(protein.rounded())),
                       unit: d.proteinTarget.map { "/ \(Num.int($0)) г" } ?? "г",
                       caption: "белок", progress: share(protein, d.proteinTarget), tint: Palette.food)
            }
            if let spend = spentFigure {
                Figure(value: Num.int(Int(spend.main.amount.rounded())), unit: Words.currency(spend.main.currency),
                       caption: spend.caption, progress: spend.progress, tint: Palette.money)
            }
            if let sleep = d.sleepMinutes {
                Figure(value: "\(sleep / 60) ч \(String(format: "%02d", sleep % 60))",
                       caption: d.pulse.map { "сон · пульс \($0)" } ?? "сон",
                       progress: min(1, Double(sleep) / 480), tint: Palette.body)
            }
        }

        DayRibbon(spans: d.ribbon, now: d.now)
        .padding(.top, Space.xs)

        if let cue = shell.cue(for: .today) { AniCueLine(cue: cue) }

        if day == 1 {
            let waiting = shell.waiting
            if !waiting.isEmpty {
                BlockTitle(title: "Ждет тебя")
                Card {
                    ForEach(Array(waiting.enumerated()), id: \.element.id) { i, w in
                        Button { withAnimation(.snappy) { shell.place = w.place } } label: {
                            Row(title: w.text, subtitle: w.place.title,
                                dot: w.late ? Palette.alert : Palette.ink3, first: i == 0) {
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.ink3)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            FocusBlock()
        }

        BlockTitle(title: "Дальше", trailing: "все задачи") {
            withAnimation(.snappy) { shell.place = .tasks }
        }
        if d.next.isEmpty {
            EmptyBlock(text: "Дальше на этот день ничего нет.", action: "Задача") { shell.open(.task) }
        } else {
            Card {
                ForEach(Array(d.next.enumerated()), id: \.element.id) { i, n in
                    Row(leading: n.time, title: n.title, first: i == 0) {
                        if n.ani {
                            Circle().fill(Palette.honey).frame(width: 8, height: 8)
                        } else {
                            Text(n.kind).font(Typo.meta).foregroundStyle(Palette.ink2)
                        }
                    }
                }
            }
        }

        if !d.habits.isEmpty {
            BlockTitle(title: "Привычки", trailing: habitsCount + " · настроить") { shell.habitsOpen = true }
            habits
        } else {
            BlockTitle(title: "Привычки", trailing: "Завести") { shell.habitsOpen = true }
        }
    }

    // MARK: The week

    /// Averages of the week, what it cost, and the habits by days done: to
    /// look at, nothing to tap.
    @ViewBuilder private var week: some View {
        if model.week == nil && !shell.demo {
            // The week's first opening: its numbers are on their way.
            Placeholder(height: 120); Placeholder(height: 80)
        } else {
            weekReady
        }
    }

    @ViewBuilder private var weekReady: some View {
        let w = model.week ?? .init()
        Ledger {
            if let kcal = w.kcalPerDay {
                Figure(value: Num.int(Int(kcal.rounded())), unit: w.kcalTarget.map { "/ " + Num.int($0) },
                       caption: "ккал в день", progress: share(kcal, w.kcalTarget), tint: Palette.food)
            }
            if let protein = w.proteinPerDay {
                Figure(value: Num.int(Int(protein.rounded())),
                       unit: w.proteinTarget.map { "/ \(Num.int($0)) г" } ?? "г",
                       caption: "белок в день", progress: share(protein, w.proteinTarget), tint: Palette.food)
            }
            if let main = w.spent.max(by: { $0.amount < $1.amount }) {
                let others = w.spent.filter { $0.currency != main.currency && $0.amount > 0 }
                    .map { Num.int(Int($0.amount.rounded())) + " " + Words.currency($0.currency) }
                Figure(value: Num.int(Int(main.amount.rounded())), unit: Words.currency(main.currency),
                       caption: (["потрачено за неделю"] + others).joined(separator: " · "),
                       progress: main.median3.flatMap { $0 > 0 ? min(1, main.amount / $0) : nil },
                       tint: Palette.money)
            }
            if let sleep = w.sleepAvgMinutes {
                Figure(value: "\(sleep / 60) ч \(String(format: "%02d", sleep % 60))", caption: "сна в среднем",
                       progress: min(1, Double(sleep) / 480), tint: Palette.body)
            }
        }

        if !w.habits.isEmpty {
            BlockTitle(title: "Привычки")
            habitGrid(w.habits, tap: nil)
        }
    }

    /// One tap marks a habit; a counted one (water) adds one.
    private var habits: some View {
        habitGrid(d.habits) { h in withAnimation(.snappy) { model.tap(h) } }
    }

    /// The habit tiles; without `tap` they only show.
    private func habitGrid(_ items: [TodayModel.Habit], tap: ((TodayModel.Habit) -> Void)?) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible())], spacing: Space.s) {
            ForEach(items) { h in
                Group {
                    if let tap {
                        Button { tap(h) } label: { tile(h) }.buttonStyle(.plain)
                    } else {
                        tile(h)
                    }
                }
                .accessibilityLabel(h.title + (h.count.map { ", " + $0 } ?? "") + (h.done ? ", сделано" : ""))
            }
        }
    }

    private func tile(_ h: TodayModel.Habit) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: h.done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 22))
                .foregroundStyle(h.done ? Palette.ink : Palette.ink3)
            Text(h.title).font(Typo.callout).foregroundStyle(h.done ? Palette.ink2 : Palette.ink)
                .strikethrough(h.done, color: Palette.ink3)
            Spacer(minLength: 0)
            if let c = h.count { Text(c).font(Typo.small).foregroundStyle(Palette.ink2) }
        }
        .padding(.horizontal, 14).frame(height: 52)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
    }

    /// "2 из 4": done today of the active habits.
    private var habitsCount: String {
        let done = d.habitsDone ?? d.habits.filter(\.done).count
        let total = d.habitsTotal ?? d.habits.count
        return "\(done) из \(total)"
    }

    private func share(_ value: Double, _ target: Int?) -> Double? {
        guard let target, target > 0 else { return nil }
        return min(1, value / Double(target))
    }

    /// Spent today: the currency with the most in the figure, the others in
    /// its caption, each in its own currency (never summed). The bar is the
    /// day against an ordinary day of the last three months (their median
    /// month over the days of this one).
    private var spentFigure: (main: TodayModel.Spend, caption: String, progress: Double?)? {
        guard let main = d.spent.max(by: { $0.amount < $1.amount }) else { return nil }
        let others = d.spent.filter { $0.currency != main.currency && $0.amount > 0 }
            .map { Num.int(Int($0.amount.rounded())) + " " + Words.currency($0.currency) }
        let caption = (["потрачено сегодня"] + others).joined(separator: " · ")
        let days = Double(Day.calendar.range(of: .day, in: .month, for: .now)?.count ?? 30)
        let progress = main.median3.flatMap { $0 > 0 ? min(1, main.amount / ($0 / days)) : nil }
        return (main, caption, progress)
    }

    // MARK: Empty and loading

    @ViewBuilder private var empty: some View {
        Ledger {
            Figure(value: "0", unit: d.kcalTarget.map { "/ " + Num.int($0) }, caption: "ккал", progress: 0,
                   tint: Palette.food)
            Figure(value: "0", unit: Words.currency(spentFigure?.main.currency ?? "KZT"), caption: "потрачено сегодня",
                   progress: 0, tint: Palette.money)
        }
        AniLine(text: "Утро чистое. Начнем с завтрака или с воды?", action: "Записать", mood: .bright) { shell.open(.auto) }
        BlockTitle(title: "Дальше")
        EmptyBlock(text: "На сегодня ничего не запланировано. Задачи и встречи с сайта появятся здесь.",
                   action: "Задача") { shell.open(.task) }
    }

    @ViewBuilder private var loading: some View {
        Ledger {
            ForEach(0..<4, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    Placeholder(width: 110, height: 26); Placeholder(width: 70, height: 11); Placeholder(height: 3)
                }
            }
        }
        Placeholder(height: 22)
        Card {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: Space.m) { Placeholder(width: 40); Placeholder(width: 160); Spacer() }
                    .frame(height: 52)
            }
        }
    }
}
