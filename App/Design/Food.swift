import SwiftUI

struct FoodScreen: View {
    @Environment(Shell.self) private var shell
    @State private var part = UserDefaults.standard.bool(forKey: "plan") ? 1 : 0
    @State private var scanning = false
    @State private var scanProblem: String?
    @State private var goals = UserDefaults.standard.bool(forKey: "foodgoals")
    @State private var newProduct = false
    @State private var editing: FoodItem?
    @State private var meal: FoodModel.Meal? = UserDefaults.standard.bool(forKey: "meal")
        ? FoodModel.Snapshot.demo.meals.first : nil

    private var model: FoodModel { shell.food }
    private var day: FoodModel.Snapshot { model.day }

    /// The site has no meal plan: "План" is the design's proposal and shows
    /// on the example day only.
    private var pills: [String] { shell.demo ? ["Дневник", "План", "Продукты"] : ["Дневник", "Продукты"] }
    private var shown: String { pills.indices.contains(part) ? pills[part] : pills[0] }

    var body: some View {
        // The design drew this header with her plain face; the example day keeps it.
        Page(title: "Еда", note: shell.demo ? "Пн, 9 нояб." : Day.label(), mood: shell.demo ? .fine : shell.mood) {
            Pills(items: pills, selected: $part)
            switch (shell.load, shown) {
            case (.loading, _): Placeholder(height: 120)
            case (_, "План"): plan
            case (_, "Продукты"): products
            case (.empty, _): empty
            default: diary
            }
        }
        .task { await model.reload() }
        .sheet(isPresented: $goals) { FoodGoalsSheet().setupSheet() }
        .sheet(isPresented: $newProduct) { ProductSheet(item: nil).setupSheet() }
        .sheet(item: $editing) { ProductSheet(item: $0).setupSheet() }
        .sheet(item: $meal) { MealSheet(meal: $0).setupSheet() }
    }

    // MARK: Diary

    @ViewBuilder private var diary: some View {
        hero
        HStack(spacing: Space.l) {
            macro("Белок", day.protein, day.proteinTarget)
            macro("Жиры", day.fat, day.fatTarget)
            macro("Углеводы", day.carbs, day.carbsTarget)
        }

        if let cue = shell.cue(for: .food) { AniCueLine(cue: cue) }

        Card {
            ForEach(Array(day.meals.enumerated()), id: \.element.id) { i, m in
                Row(leading: m.time ?? "", title: m.title, subtitle: m.items, first: i == 0) {
                    if let k = m.kcal {
                        Text("\(Num.int(k)) ккал").font(Typo.small).foregroundStyle(Palette.ink2)
                    }
                    PlusButton { shell.open(.food) }
                }
                // A meal with entries opens them to change or take out.
                .onTapGesture { if !m.names.isEmpty { meal = m } }
            }
        }

        waterRow

        if !day.frequent.isEmpty {
            BlockTitle(title: "Часто ешь", trailing: "в одно касание")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s) {
                    ForEach(day.frequent) { f in
                        Button { withAnimation(.snappy) { model.add(f) } } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                                Text(f.name).font(Typo.callout)
                            }
                            .foregroundStyle(Palette.ink)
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

        Button { scanning = true } label: {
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
        .sheet(isPresented: $scanning) {
            ScannerSheet { code in
                scanning = false
                scanProblem = nil
                Task {
                    let problem = await model.addScanned(code: code)
                    withAnimation(.snappy) { scanProblem = problem }
                }
            }
        }
        if let scanProblem {
            Text(scanProblem).font(Typo.meta).foregroundStyle(Palette.alert)
        }
    }

    /// The day's kcal; with a target, of it, with what is left and a bar.
    /// Without one (the profile is not complete) the number alone.
    @ViewBuilder private var hero: some View {
        let kcal = Int(day.kcal.rounded())
        // The day against its goal; a tap opens the goals.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Num.int(kcal)).font(Typo.hero).foregroundStyle(Palette.ink)
            Text(day.kcalTarget.map { "/ \(Num.int($0)) ккал" } ?? "ккал")
                .font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
            Spacer()
            if let t = day.kcalTarget {
                Text(kcal <= t ? "осталось \(Num.int(t - kcal))" : "сверх \(Num.int(kcal - t))")
                    .font(Typo.meta).foregroundStyle(Palette.ink2)
            } else {
                Text("задать цель").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { goals = true }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Цели питания")
        if let t = day.kcalTarget {
            Progress(value: t > 0 ? min(1, day.kcal / Double(t)) : 0, tint: Palette.food, height: 4)
        }
    }

    private func macro(_ title: String, _ value: Double, _ goal: Int?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(value.rounded()))").font(Typo.number(19))
                Text(goal.map { "/ \($0) г" } ?? "г").font(Typo.number(12, .medium)).foregroundStyle(Palette.ink3)
            }
            .foregroundStyle(Palette.ink)
            Text(title).font(Typo.meta).foregroundStyle(Palette.ink2)
            if let goal {
                Progress(value: goal > 0 ? min(1, value / Double(goal)) : 0, tint: Palette.food)
            }
        }
    }

    /// The example day drawn empty (-load empty) has drunk nothing either.
    private var waterMl: Int { shell.demo && shell.forcedLoad == .empty ? 0 : day.waterMl }

    /// Water in one tap: each glass is 250 ml; the whole row is the button.
    private var waterRow: some View {
        let glasses = max(1, min(12, day.waterGoalMl / 250))
        let full = waterMl / 250
        return Button { withAnimation(.snappy) { model.addWater() } } label: {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Вода").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                    Text("\(Num.dec(Double(waterMl) / 1000, 2)) из \(Num.trim(Double(day.waterGoalMl) / 1000)) л")
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0..<glasses, id: \.self) { i in
                        Capsule().fill(i < full ? Palette.food : Palette.line).frame(width: 9, height: 22)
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

    // MARK: Products

    /// The person's own products; "+" writes one serving to the meal of now.
    @ViewBuilder private var products: some View {
        Card {
            Button { goals = true } label: {
                Row(title: "Цели питания", subtitle: goalsNote, first: true) {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink3)
                }
            }
            .buttonStyle(.plain)
        }
        BlockTitle(title: "Свои продукты", trailing: "Новый") { newProduct = true }
        if day.products.isEmpty {
            EmptyBlock(text: "Своих продуктов пока нет. Продукт пишется на 100 г или 100 мл и добавляется в еду в одно касание.",
                       action: "Новый продукт") { newProduct = true }
        } else {
            Card {
                ForEach(Array(day.products.enumerated()), id: \.element.id) { i, item in
                    Row(title: item.name, subtitle: productNote(item), first: i == 0) {
                        PlusButton { withAnimation(.snappy) { model.add(item) } }
                    }
                    .contextMenu {
                        Button("Изменить", systemImage: "pencil") { editing = item }
                        Button("Удалить", systemImage: "trash", role: .destructive) {
                            Task { if await shell.foodSetup.deleteItem(item.id) { await model.reload() } }
                        }
                    }
                }
            }
        }
    }

    /// "2 000 ккал · белок 120 г · вода 2 л".
    private var goalsNote: String {
        var parts: [String] = []
        if let k = day.kcalTarget { parts.append("\(Num.int(k)) ккал") }
        if let p = day.proteinTarget { parts.append("белок \(p) г") }
        parts.append("вода " + Num.dec(Double(day.waterGoalMl) / 1000) + " л")
        return parts.isEmpty ? "не заданы" : parts.joined(separator: " · ")
    }

    /// "Простоквашино · 121 ккал / 100 г".
    private func productNote(_ item: FoodItem) -> String {
        let per = item.per == "100ml" ? "100 мл" : "100 г"
        let kcal = "\(Num.int(Int(item.kcal.rounded()))) ккал / \(per)"
        return item.brand.isEmpty ? kcal : item.brand + " · " + kcal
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
            ForEach(Array(FoodModel.demoPlan.enumerated()), id: \.offset) { i, p in
                Row(leading: p.time, title: p.title, subtitle: "\(p.kcal) ккал", first: i == 0) {
                    if p.eaten {
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.food)
                            .frame(width: Radius.tap, height: Radius.tap)
                    } else {
                        Text("Готово").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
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
            Text(day.kcalTarget.map { "/ \(Num.int($0)) ккал" } ?? "ккал")
                .font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
        }
        if day.kcalTarget != nil {
            Progress(value: 0, tint: Palette.food, height: 4)
        }
        EmptyBlock(text: "Сегодня еще ничего не записано. Скажи, что было в тарелке, или выбери из частого.",
                   action: FoodModel.meal(at: shell.hour).title) { shell.open(.food) }
        waterRow
    }
}
