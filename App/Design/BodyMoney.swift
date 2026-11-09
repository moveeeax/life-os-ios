import SwiftUI

struct BodyScreen: View {
    @Environment(Shell.self) private var shell
    @State private var part = 0

    var body: some View {
        Page(title: "Тело", note: "неделя", mood: .bright) {
            Pills(items: ["Сводка", "Тренировки", "Замеры"], selected: $part)
            if shell.load == .loading {
                Placeholder(height: 200)
            } else if shell.load == .empty {
                EmptyBlock(text: "Браслет еще ничего не прислал. Сон, шаги и пульс появятся после синхронизации Mi Fitness.")
                EmptyBlock(text: "Замеров сантиметром нет.", action: "Первый замер") { shell.open(.measure) }
            } else {
                switch part {
                case 1: training
                case 2: measures
                default: summary
                }
            }
        }
    }

    // MARK: Summary

    @ViewBuilder private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("7 ч 12").font(Typo.hero).foregroundStyle(Palette.ink)
            Text("сна").font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
            Spacer()
            Text("глубокий 1 ч 38").font(Typo.meta).foregroundStyle(Palette.ink2)
        }
        Spark(values: Sample.sleep, tint: Palette.body, bars: true).frame(height: 44)

        if shell.aniWants {
            AniLine(text: "Талию не мерили 12 дней. Сделаем сегодня?", action: "Замер") { shell.open(.measure) }
        }

        Grid(horizontalSpacing: Space.l, verticalSpacing: Space.l) {
            GridRow {
                metric("81,4", "кг", "вес · −1,0 за 7 дней", Sample.weight)
                metric(Num.int(3900), "", "шагов · цель 8 000", Sample.steps, bars: true)
            }
            GridRow {
                metric("58", "уд/мин", "пульс в покое", Sample.pulse)
                metric("72", "", "готовность к тренировке", [60, 66, 58, 70, 74, 69, 72])
            }
        }

        BlockTitle(title: "Неделя тренировок", trailing: "0 из 4 · сегодня ноги")
        week
        Button { withAnimation(.snappy) { shell.workout = true } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ноги, 18:30").font(Typo.bodyStrong)
                    Text("Присед, румынская тяга, выпады · ~55 мин").font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                Spacer()
                Text("Начать").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.onInk)
                    .padding(.horizontal, 16).frame(height: 40).background(Palette.ink, in: Capsule())
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.l)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
    }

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
            ForEach(Array(["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"].enumerated()), id: \.offset) { i, d in
                // Monday is today: nothing done yet; planned days are rings,
                // today's is filled, a done day would be solid with a tick.
                let planned = [true, false, true, false, true, false, true]
                VStack(spacing: 6) {
                    Text(d).font(Typo.caption).foregroundStyle(i == 0 ? Palette.ink : Palette.ink2)
                    Circle()
                        .fill(i == 0 ? Palette.body.opacity(0.22) : .clear)
                        .overlay(Circle().strokeBorder(planned[i] ? Palette.body : Palette.line,
                                                       lineWidth: i == 0 ? 2.5 : 1.5))
                        .frame(width: 34, height: 34)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private var training: some View {
        week
        Card {
            ForEach(Array([("Пн", "Ноги", "сегодня, 18:30"), ("Ср", "Спина и бицепс", "был 4 нояб. · 52 мин"),
                           ("Пт", "Грудь и плечи", "был 6 нояб. · 48 мин"), ("Вс", "Кардио 30 мин", "был 8 нояб.")]
                .enumerated()), id: \.offset) { i, w in
                Row(leading: w.0, title: w.1, subtitle: w.2, first: i == 0) {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink3)
                }
            }
        }
    }

    @ViewBuilder private var measures: some View {
        Card {
            ForEach(Array([("Талия", "84,0 см", "28 окт. · −1,5"), ("Грудь", "102 см", "28 окт."),
                           ("Бедра", "98 см", "28 окт."), ("Шея", "39 см", "12 окт."), ("Рука", "35,5 см", "12 окт.")]
                .enumerated()), id: \.offset) { i, m in
                Row(title: m.0, subtitle: m.2, first: i == 0) {
                    Text(m.1).font(Typo.row).foregroundStyle(Palette.ink)
                    PlusButton { shell.open(.measure) }
                }
            }
        }
    }
}

// MARK: Money

struct MoneyScreen: View {
    @Environment(Shell.self) private var shell
    @State private var part = 0

    var body: some View {
        Page(title: "Деньги", note: "ноябрь") {
            Pills(items: ["Расходы", "Доходы", "Счета", "Бюджеты"], selected: $part)
            if shell.load == .loading {
                Placeholder(height: 160)
            } else if shell.load == .empty {
                EmptyBlock(text: "В ноябре трат пока нет. Напиши «кофе 1200» или пришли чек фото.",
                           action: "Трата") { shell.open(.spend) }
            } else {
                switch part {
                case 1: incomes
                case 2: accounts
                case 3: budgets
                default: spending
                }
            }
        }
    }

    /// Each currency has its own total; they are never added together.
    @ViewBuilder private var spending: some View {
        Ledger {
            Figure(value: Num.int(186_400), unit: "₸", caption: "из 300\u{202F}000 · ноябрь", progress: 0.62,
                   tint: Palette.money)
            Figure(value: "240", unit: "$", caption: "из 600 · ноябрь", progress: 0.4, tint: Palette.money)
        }
        Text("Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $").font(Typo.meta).foregroundStyle(Palette.ink2)

        Card {
            ForEach(Array(Sample.categories.enumerated()), id: \.element.id) { i, c in
                Row(title: c.title, first: i == 0) {
                    Text("\(Num.int(c.spent)) \(c.currency)").font(Typo.row)
                        .foregroundStyle((c.budget.map { c.spent > $0 } ?? false) ? Palette.alert : Palette.ink)
                    PlusButton { shell.open(.spend) }
                }
            }
        }

        BlockTitle(title: "Последние")
        Card {
            ForEach(Array([("13:20", "Кафе · Kaspi", "Капучино, сырник", "2 400 ₸"),
                           ("09:05", "Транспорт · Kaspi", "Яндекс Go", "1 600 ₸"),
                           ("вчера", "Подписки · Freedom", "iCloud+", "3 $")].enumerated()), id: \.offset) { i, t in
                Row(leading: t.0, title: t.1, subtitle: t.2, first: i == 0) {
                    Text(t.3).font(Typo.row).foregroundStyle(Palette.ink)
                }
            }
        }
    }

    @ViewBuilder private var incomes: some View {
        Ledger {
            Figure(value: Num.int(984_120), unit: "₸", caption: "доходы за ноябрь")
            Figure(value: Num.int(1200), unit: "$", caption: "доходы за ноябрь")
        }
        Card {
            ForEach(Array(Sample.incomes.enumerated()), id: \.element.id) { i, x in
                Row(leading: x.date, title: x.title, first: i == 0) {
                    Text("+\(x.amount) \(x.currency)").font(Typo.row).foregroundStyle(Palette.money)
                }
            }
        }
    }

    @ViewBuilder private var accounts: some View {
        Text("Остатки по счетам; итог по каждой валюте отдельно.").font(Typo.meta).foregroundStyle(Palette.ink2)
        Ledger {
            Figure(value: Num.int(440_300), unit: "₸", caption: "2 счета")
            Figure(value: Num.int(1840), unit: "$", caption: "1 счет")
            Figure(value: "620", unit: "€", caption: "1 счет")
        }
        Card {
            ForEach(Array(Sample.accounts.enumerated()), id: \.element.id) { i, a in
                Row(title: a.title, subtitle: a.bank.isEmpty ? nil : a.bank, first: i == 0) {
                    Text("\(a.balance) \(a.currency)").font(Typo.row).foregroundStyle(Palette.ink)
                }
            }
        }
        HStack(spacing: Space.s) {
            ForEach(["Перевод", "Обмен", "Снять наличные"], id: \.self) { s in
                Text(s).font(Typo.callout).foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(Palette.paper, in: Capsule())
            }
        }
    }

    @ViewBuilder private var budgets: some View {
        ForEach(Sample.categories.filter { $0.budget != nil }) { c in
            let b = c.budget!
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(c.title).font(Typo.body).foregroundStyle(Palette.ink)
                    Spacer()
                    Text("\(Num.int(c.spent)) / \(Num.int(b)) \(c.currency)").font(Typo.small)
                        .foregroundStyle(c.spent > b ? Palette.alert : Palette.ink2)
                }
                Progress(value: Double(c.spent) / Double(b), tint: Palette.money, height: 5)
            }
            .padding(.vertical, Space.xs)
        }
        AniLine(text: "Кафе уже на 3 800 ₸ выше бюджета, а месяц прошел на треть.", action: nil, mood: .asking)
    }
}
