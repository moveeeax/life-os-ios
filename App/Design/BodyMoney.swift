import SwiftUI

struct BodyScreen: View {
    @Environment(Shell.self) private var shell
    @State private var part = UserDefaults.standard.string(forKey: "bodypart").flatMap(Int.init) ?? 0
    @State private var stepsGoalOpen = UserDefaults.standard.bool(forKey: "stepsgoal")
    @State private var routine: RoutineEdit? = UserDefaults.standard.bool(forKey: "routine")
        ? RoutineEdit(id: "r1", new: false) : nil

    private var w: BodyModel.Snapshot { shell.body.week }

    var body: some View {
        Page(title: "Тело", note: "неделя", mood: shell.mood) {
            Pills(items: ["Сводка", "Тренировки", "Замеры"], selected: $part)
            if shell.load == .loading {
                Placeholder(height: 200)
            } else if shell.load == .empty {
                bandEmpty
                tapeEmpty
            } else {
                switch part {
                case 1: training
                case 2: measures
                default: summary
                }
            }
        }
        .sheet(isPresented: $stepsGoalOpen) {
            StepsGoalSheet()
                .presentationDetents([.medium])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    private var bandEmpty: some View {
        EmptyBlock(text: "Браслет еще ничего не прислал. Сон, шаги и пульс появятся после синхронизации Mi Fitness.")
    }

    private var tapeEmpty: some View {
        EmptyBlock(text: "Замеров сантиметром нет.", action: "Первый замер") { shell.open(.measure) }
    }

    // MARK: Summary

    @ViewBuilder private var summary: some View {
        if w.bandEmpty {
            bandEmpty
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(w.sleepMinutes.map(Words.duration) ?? "—").font(Typo.hero).foregroundStyle(Palette.ink)
                Text("сна").font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
                Spacer()
                if let deep = w.deepMinutes {
                    Text("глубокий " + Words.duration(deep)).font(Typo.meta).foregroundStyle(Palette.ink2)
                }
            }
            Spark(values: w.sleep7, tint: Palette.body, bars: true).frame(height: 44)
        }

        if let cue = shell.cue(for: .body) { AniCueLine(cue: cue) }

        // Scales without a band still have a weight to show.
        if !w.bandEmpty || w.weight != nil {
            Grid(horizontalSpacing: Space.l, verticalSpacing: Space.l) {
                GridRow {
                    metric(w.weight.map { Num.dec($0) } ?? "—", "кг", weightCaption, w.weight7)
                    Button { stepsGoalOpen = true } label: {
                        metric(w.steps.map(Num.int) ?? "—", "", "шагов · цель " + plain(Num.int(shell.body.stepsTarget)),
                               w.steps7, bars: true)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Изменить цель шагов")
                }
                GridRow {
                    metric(w.pulse.map(String.init) ?? "—", "уд/мин", "пульс в покое", w.pulse7)
                    metric(w.readiness?.score.map(String.init) ?? "—", "", "готовность к тренировке", w.readiness7)
                }
            }
        }

        BlockTitle(title: "Неделя тренировок", trailing: weekLine)
        week
        Button {
            if let id = w.activeSessionId { shell.resumeWorkout(id: id) }
            else { shell.startWorkout(routineId: w.todayRoutine?.id) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(startTitle).font(Typo.bodyStrong)
                    Text(startNote).font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                Spacer()
                Text(w.activeSessionId == nil ? "Начать" : "Продолжить")
                    .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.onInk)
                    .padding(.horizontal, 16).frame(height: 40).background(Palette.ink, in: Capsule())
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.l)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// "вес · −1,0 за 7 дней".
    private var weightCaption: String {
        guard let d = w.weightDelta7, abs(d) >= 0.05 else { return "вес" }
        return "вес · " + (d < 0 ? "\u{2212}" : "+") + Num.dec(abs(d)) + " за 7 дней"
    }

    /// "0 из 4 · сегодня ноги".
    private var weekLine: String {
        let done = w.weekDone.filter { $0 }.count, planned = w.weekPlan.filter { $0 }.count
        let head = planned == 0 ? Words.plural(done, "тренировка", "тренировки", "тренировок") : "\(done) из \(planned)"
        return head + (w.todayRoutine.map { " · сегодня " + $0.name.lowercased() } ?? "")
    }

    /// "Ноги, 18:30".
    private var startTitle: String {
        if let r = w.todayRoutine { return r.name + (r.time.map { ", " + $0 } ?? "") }
        return w.activeSessionId == nil ? "Свободная тренировка" : "Тренировка"
    }

    /// "Присед, румынская тяга, выпады · ~55 мин".
    private var startNote: String {
        if let r = w.todayRoutine { return r.exercises + (r.minutes.map { " · ~\($0) мин" } ?? "") }
        return w.activeSessionId == nil ? "на сегодня в плане ничего" : "идет сейчас"
    }

    /// The design's figures keep plain spaces between thousands.
    private func plain(_ s: String) -> String { s.replacingOccurrences(of: "\u{202F}", with: " ") }

    private func metric(_ value: String, _ unit: String, _ caption: String, _ values: [Double], bars: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(Typo.ledger).foregroundStyle(Palette.ink)
                Text(unit).font(Typo.number(13, .medium)).foregroundStyle(Palette.ink3)
            }
            Spark(values: values, tint: Palette.body, bars: bars).frame(height: 28)
            Text(caption).font(Typo.meta).foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var week: some View {
        HStack(spacing: 6) {
            ForEach(Array(BodyModel.weekdays.enumerated()), id: \.offset) { i, d in
                // Planned days are rings, today's is filled, a done day is
                // solid with a tick.
                let today = i == w.today, done = w.weekDone[i]
                VStack(spacing: 6) {
                    Text(d).font(Typo.caption).foregroundStyle(today ? Palette.ink : Palette.ink2)
                    Circle()
                        .fill(done ? Palette.body : today ? Palette.body.opacity(0.22) : .clear)
                        .overlay(Circle().strokeBorder(w.weekPlan[i] || done ? Palette.body : Palette.line,
                                                       lineWidth: today ? 2.5 : 1.5))
                        .overlay {
                            if done {
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 34, height: 34)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private var training: some View {
        week
        Card {
            ForEach(Array(w.routines.enumerated()), id: \.element.id) { i, r in
                Button { routine = RoutineEdit(id: r.id, new: false) } label: {
                    Row(leading: r.day, title: r.name, subtitle: r.note, first: i == 0) {
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink3)
                    }
                }
                .buttonStyle(.plain)
            }
            Button { routine = RoutineEdit(id: UUID().uuidString.lowercased(), new: true) } label: {
                Row(title: "Новая программа", subtitle: "упражнения, подходы и день недели", first: w.routines.isEmpty) {
                    Image(systemName: "plus").foregroundStyle(Palette.ink2)
                }
            }
            .buttonStyle(.plain)
        }
        .sheet(item: $routine) { r in
            RoutineEditor(edit: r)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    @ViewBuilder private var measures: some View {
        if w.measures.isEmpty {
            tapeEmpty
        } else {
            Card {
                ForEach(Array(w.measures.enumerated()), id: \.element.id) { i, m in
                    Row(title: m.title, subtitle: m.note, first: i == 0) {
                        Text(m.value).font(Typo.row).foregroundStyle(Palette.ink)
                        PlusButton { shell.open(.measure) }
                    }
                }
            }
        }
    }
}

// MARK: Money

struct MoneyScreen: View {
    @Environment(Shell.self) private var shell
    /// -part 2 opens on the accounts (tools/shots.sh).
    @State private var part = UserDefaults.standard.string(forKey: "part").flatMap(Int.init) ?? 0
    /// Empty accounts shown under the list (folded by default; -empty 1 opens them).
    @State private var showEmpty = UserDefaults.standard.bool(forKey: "empty")
    @State private var sheet: MoneySheet? = UserDefaults.standard.bool(forKey: "transfer")
        ? .transfer(exchange: false, cash: false) : nil
    @State private var row: MoneyTransaction? = UserDefaults.standard.bool(forKey: "txedit")
        ? MoneyModel.demoTransactions["r1"] : nil

    /// A row of the month opens its editing sheet.
    private func openRow(_ id: String) {
        row = shell.money.transactions[id]
    }

    private var m: MoneyModel.Snapshot { shell.money.month }

    var body: some View {
        // The design drew this header with her plain face; the example day keeps it.
        Page(title: "Деньги", note: m.monthName, mood: shell.demo ? .fine : shell.mood) {
            Pills(items: ["Расходы", "Доходы", "Счета", "Бюджеты"], selected: $part)
            if shell.load == .loading {
                Placeholder(height: 160)
            } else if shell.load == .empty {
                EmptyBlock(text: "В \(m.monthIn) трат пока нет. Напиши «кофе 1200» или пришли чек фото.",
                           action: "Трата") { shell.open(.spend) }
            } else {
                switch part {
                case 1: incomes
                case 2: accounts
                case 3: budgets
                default: spending
                }
            }
        }        .sheet(item: $sheet) { MoneySheetView(sheet: $0).setupSheet() }
        .sheet(item: $row) { TransactionSheet(tx: $0).setupSheet() }
    }

    /// Each currency has its own total; they are never added together.
    @ViewBuilder private var spending: some View {
        Ledger {
            ForEach(m.totals.filter { $0.expense > 0 }, id: \.currency) { t in
                Figure(value: Num.int(Int(t.expense.rounded())), unit: Words.currency(t.currency),
                       caption: t.budget.map { "из \(Num.int(Int($0.rounded()))) · \(m.monthName)" } ?? m.monthName,
                       progress: t.budget.map { $0 > 0 ? t.expense / $0 : 1 }, tint: Palette.money)
            }
        }
        if let line = m.todayLine {
            Text(line).font(Typo.meta).foregroundStyle(Palette.ink2)
        }

        Card {
            ForEach(Array(m.categories.enumerated()), id: \.element.id) { i, c in
                Row(title: c.title, first: i == 0) {
                    Text("\(Num.int(Int(c.spent.rounded()))) \(Words.currency(c.currency))").font(Typo.row)
                        .foregroundStyle((c.budget.map { c.spent > $0 } ?? false) ? Palette.alert : Palette.ink)
                    PlusButton { shell.open(.spend) }
                }
            }
        }

        if !m.recent.isEmpty {
            BlockTitle(title: "Последние")
            Card {
                ForEach(Array(m.recent.enumerated()), id: \.element.id) { i, t in
                    Button { openRow(t.id) } label: {
                        Row(leading: t.leading, title: t.title, subtitle: t.subtitle.isEmpty ? nil : t.subtitle,
                            first: i == 0) {
                            Text(t.value).font(Typo.row).foregroundStyle(t.income ? Palette.money : Palette.ink)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var incomes: some View {
        Ledger {
            ForEach(m.totals.filter { $0.income > 0 }, id: \.currency) { t in
                Figure(value: Num.int(Int(t.income.rounded())), unit: Words.currency(t.currency),
                       caption: "доходы за \(m.monthName)")
            }
        }
        if !m.incomes.isEmpty {
            Card {
                ForEach(Array(m.incomes.enumerated()), id: \.element.id) { i, x in
                    Button { openRow(x.id) } label: {
                        Row(leading: x.leading, title: x.title, subtitle: x.subtitle.isEmpty ? nil : x.subtitle,
                            first: i == 0) {
                            Text(x.value).font(Typo.row).foregroundStyle(Palette.money)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var accounts: some View {
        Text("Остатки по счетам; итог по каждой валюте отдельно.").font(Typo.meta).foregroundStyle(Palette.ink2)
        // A currency whose accounts are all empty has nothing to say here.
        Ledger {
            ForEach(m.balances.filter { !$0.held.isEmpty }, id: \.currency) { b in
                Figure(value: b.shown, unit: Words.currency(b.currency), caption: Words.accounts(b.held.count))
            }
        }
        let all = MoneyModel.ordered(m.balances)
        let held = all.filter { !$0.empty }, empty = all.filter(\.empty)
        if !all.isEmpty {
            Card {
                ForEach(Array(held.enumerated()), id: \.element.id) { i, a in accountRow(a, first: i == 0) }
                if !empty.isEmpty {
                    // Empty accounts stay out of sight until asked for.
                    Button { withAnimation(.snappy) { showEmpty.toggle() } } label: {
                        Row(title: showEmpty ? "Скрыть пустые" : "Пустые счета",
                            subtitle: showEmpty ? nil : empty.map(\.title).prefix(3).joined(separator: ", ")
                                + (empty.count > 3 ? " и еще \(empty.count - 3)" : ""),
                            first: held.isEmpty) {
                            HStack(spacing: 6) {
                                Text("\(empty.count)").font(Typo.small).foregroundStyle(Palette.ink2)
                                Image(systemName: showEmpty ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink3)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    if showEmpty {
                        ForEach(empty) { a in accountRow(a, first: false).opacity(0.55) }
                    }
                }
            }
        }
        // Each opens its sheet; an exchange is a transfer between currencies.
        let actions: [(String, MoneySheet)] = [
            ("Перевод", .transfer(exchange: false, cash: false)), ("Обмен", .transfer(exchange: true, cash: false)),
            ("Снять наличные", .transfer(exchange: false, cash: true)), ("Новый счет", .account),
        ]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                ForEach(actions, id: \.0) { title, s in
                    Button { sheet = s } label: {
                        Text(title).font(Typo.callout).foregroundStyle(Palette.ink)
                            .padding(.horizontal, 14).frame(height: 44)
                            .background(Palette.paper, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.edge)
        }
        .padding(.horizontal, -Space.edge)
    }

    private func accountRow(_ a: MoneyModel.Acc, first: Bool) -> some View {
        Row(title: a.title, subtitle: a.bank.isEmpty ? nil : a.bank, first: first) {
            Text(a.balance).font(Typo.row).foregroundStyle(Palette.ink)
        }
    }

    @ViewBuilder private var budgets: some View {
        ForEach(m.budgets) { c in
            let b = c.budget ?? 0
            Button { if let cat = shell.money.categoryList.first(where: { $0.id == c.id }) { sheet = .budget(cat) } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(c.title).font(Typo.body).foregroundStyle(Palette.ink)
                    Spacer()
                    Text("\(Num.int(Int(c.spent.rounded()))) / \(Num.int(Int(b.rounded()))) \(Words.currency(c.currency))")
                        .font(Typo.small)
                        .foregroundStyle(c.spent > b ? Palette.alert : Palette.ink2)
                }
                Progress(value: b > 0 ? c.spent / b : 1, tint: Palette.money, height: 5)
            }
            .padding(.vertical, Space.xs)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        let budgeted = Set(m.budgets.map(\.id))
        let without = shell.money.categoryList.filter {
            $0.kind == "expense" && !$0.archived && $0.budgetMax == nil && !budgeted.contains($0.id)
        }
        if !without.isEmpty {
            BlockTitle(title: "Без бюджета")
            Card {
                ForEach(Array(without.enumerated()), id: \.element.id) { i, cat in
                    Button { sheet = .budget(cat) } label: {
                        Row(title: cat.name, first: i == 0) {
                            Image(systemName: "plus").foregroundStyle(Palette.ink2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if let cue = shell.cue(for: .money) { AniCueLine(cue: cue) }
    }
}
