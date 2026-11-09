import SwiftUI

struct FoodScreen: View {
    @Environment(Shell.self) private var shell
    @State private var part = UserDefaults.standard.bool(forKey: "plan") ? 1 : 0
    @State private var water = UserDefaults.standard.string(forKey: "load") == "empty" ? 0 : 5

    var body: some View {
        Page(title: "Еда", note: "Пн, 9 нояб.") {
            Pills(items: ["Дневник", "План", "Продукты"], selected: $part)
            switch (shell.load, part) {
            case (.loading, _): Placeholder(height: 120)
            case (_, 1): plan
            case (.empty, _): empty
            default: diary
            }
        }
    }

    // MARK: Diary

    @ViewBuilder private var diary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Num.int(1240)).font(Typo.hero).foregroundStyle(Palette.ink)
            Text("/ 2 000 ккал").font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
            Spacer()
            Text("осталось 760").font(Typo.meta).foregroundStyle(Palette.ink2)
        }
        Progress(value: 0.62, tint: Palette.food, height: 4)
        HStack(spacing: Space.l) {
            macro("Белок", 58, 120)
            macro("Жиры", 44, 70)
            macro("Углеводы", 142, 220)
        }

        if shell.aniWants {
            AniLine(text: "По плану перекус в 16:30: творог и банан. Записать как есть?", action: "Да") {}
        }

        Card {
            ForEach(Array(Sample.meals.enumerated()), id: \.element.id) { i, m in
                Row(leading: m.time ?? "", title: m.title, subtitle: m.items, first: i == 0) {
                    if let k = m.kcal {
                        Text("\(Num.int(k)) ккал").font(Typo.small).foregroundStyle(Palette.ink2)
                    }
                    PlusButton { shell.open(.food) }
                }
            }
        }

        waterRow

        BlockTitle(title: "Часто ешь", trailing: "в одно касание")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                ForEach(Sample.frequent, id: \.self) { f in
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                        Text(f).font(Typo.callout)
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(Palette.paper, in: Capsule())
                }
            }
            .padding(.horizontal, Space.edge)
        }
        .padding(.horizontal, -Space.edge)

        Button {} label: {
            HStack(spacing: Space.m) {
                Image(systemName: "barcode.viewfinder").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Сканер штрихкода").font(Typo.bodyStrong)
                    Text("Продукт с упаковки, граммы потом").font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.ink3)
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.l)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func macro(_ title: String, _ value: Int, _ goal: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(value)").font(Typo.number(19))
                Text("/ \(goal) г").font(Typo.number(12, .medium)).foregroundStyle(Palette.ink3)
            }
            .foregroundStyle(Palette.ink)
            Text(title).font(Typo.meta).foregroundStyle(Palette.ink2)
            Progress(value: Double(value) / Double(goal), tint: Palette.food)
        }
    }

    /// Water in one tap: each glass is 250 ml; the whole row is the button.
    private var waterRow: some View {
        Button { withAnimation(.snappy) { water = min(8, water + 1) } } label: {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Вода").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                    Text("\(Num.dec(Double(water) * 0.25, 2)) из 2 л").font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0..<8, id: \.self) { i in
                        Capsule().fill(i < water ? Palette.food : Palette.line).frame(width: 9, height: 22)
                    }
                }
                Text("+250").font(Typo.number(14)).foregroundStyle(Palette.onInk)
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(Palette.ink, in: Capsule())
            }
            .padding(.horizontal, Space.l).frame(height: 68)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Plan

    /// The site has no meal plan yet. Proposed: the day by the clock, each meal
    /// a line with its calories; what is eaten is ticked from the diary, what is
    /// next is one tap to log as planned.
    @ViewBuilder private var plan: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("2 100").font(Typo.hero).foregroundStyle(Palette.ink)
            Text("ккал по плану").font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
        }
        Text("Белок 140 г · рабочий день · Пн–Пт одинаково").font(Typo.meta).foregroundStyle(Palette.ink2)

        AniLine(text: "Следующий по плану перекус в 16:30. Напомню за 10 минут.", action: nil, mood: .fine)

        Card {
            ForEach(Array(Sample.plan.enumerated()), id: \.offset) { i, p in
                Row(leading: p.0, title: p.1, subtitle: "\(p.2) ккал", first: i == 0) {
                    if p.3 {
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.food)
                            .frame(width: Radius.tap, height: Radius.tap)
                    } else {
                        Text("Съел").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                            .padding(.horizontal, 12).frame(height: 34)
                            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                    }
                }
            }
        }

        BlockTitle(title: "Неделя")
        HStack(spacing: 6) {
            ForEach(Array(["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"].enumerated()), id: \.offset) { i, d in
                VStack(spacing: 6) {
                    Text(d).font(Typo.caption).foregroundStyle(i == 0 ? Palette.ink : Palette.ink2)
                    RoundedRectangle(cornerRadius: 8)
                        .fill(i == 0 ? Palette.food : (i >= 5 ? Palette.food.opacity(0.35) : Palette.food.opacity(0.6)))
                        .frame(height: i >= 5 ? 34 : 44)
                }
                .frame(maxWidth: .infinity)
            }
        }
        Text("Сб и Вс: свободные дни, план 2 400 ккал").font(Typo.meta).foregroundStyle(Palette.ink2)
    }

    @ViewBuilder private var empty: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("0").font(Typo.hero).foregroundStyle(Palette.ink)
            Text("/ 2 000 ккал").font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
        }
        Progress(value: 0, tint: Palette.food, height: 4)
        EmptyBlock(text: "Сегодня еще ничего не записано. Скажи, что съел, или выбери из частого.",
                   action: Sample.meal(at: shell.hour)) { shell.open(.food) }
        waterRow
    }
}
