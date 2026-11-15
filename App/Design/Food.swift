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

    /// "План" shows when the server has the meal plan module (food/plan).
    private var pills: [String] { model.plan.available ? ["Дневник", "План", "Продукты"] : ["Дневник", "Продукты"] }
    @State private var planEditor = UserDefaults.standard.bool(forKey: "planedit")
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
        .sheet(isPresented: $planEditor) { PlanSheet(date: model.plan.date).setupSheet() }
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

        mealRows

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

        scannerRow
    }

    /// The barcode scanner: on the diary and on an empty day alike.
    @ViewBuilder private var scannerRow: some View {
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

    /// The day by the clock, each meal a line with its calories; what the
    /// diary has is ticked, the rest is one tap to log as planned. Below, the
    /// week's templates by their calories.
    @ViewBuilder private var plan: some View {
        let p = model.plan
        let rows = p.rows
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Num.int(FoodPlanModel.kcal(rows))).font(Typo.hero).foregroundStyle(Palette.ink)
            Text("ккал по плану").font(Typo.number(17, .medium)).foregroundStyle(Palette.ink3)
        }
        Text(planNote(p)).font(Typo.meta).foregroundStyle(Palette.ink2)

        if let next = rows.first(where: { !planEaten($0) }) {
            AniLine(text: "Дальше по плану: \(next.title.lowercased()) в \(FoodPlanModel.clock(next.time)).",
                    action: nil, mood: .fine)
        }

        if rows.isEmpty {
            EmptyBlock(text: "На этот день плана нет. Составь его для дня недели или только на сегодня.",
                       action: "Составить") { planEditor = true }
        } else {
            Card {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    Row(leading: FoodPlanModel.clock(r.time), title: r.title, subtitle: planSub(r), first: i == 0) {
                        if planEaten(r) {
                            Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.food)
                                .frame(width: Radius.tap, height: Radius.tap)
                        } else {
                            Button { model.addPlanned(r) } label: {
                                Text("Готово").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 12).frame(height: 34)
                                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                                    .frame(minHeight: Radius.tap).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Записать \(r.title) как в плане")
                        }
                    }
                }
            }
            Button("Изменить план") { planEditor = true }
                .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                .frame(minHeight: Radius.tap)
        }

        BlockTitle(title: "Неделя")
        let today = FoodPlanModel.weekday(p.date)
        let sums = (1...7).map { FoodPlanModel.kcal(p.template($0)?.meals ?? []) }
        let top = max(sums.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(sums[i] == 0 ? Palette.line : Palette.food.opacity(i + 1 == today ? 1 : 0.5))
                        .frame(height: sums[i] == 0 ? 6 : 14 + 30 * CGFloat(sums[i]) / CGFloat(top))
                    Text(FoodPlanModel.weekdays[i]).font(Typo.caption)
                        .foregroundStyle(i + 1 == today ? Palette.ink : Palette.ink2)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(FoodPlanModel.weekdays[i]): \(sums[i] == 0 ? "без плана" : "\(sums[i]) ккал")")
            }
        }
        .frame(height: 70, alignment: .bottom)
        if let w = weekNote(sums) {
            Text(w).font(Typo.meta).foregroundStyle(Palette.ink2)
        }
    }

    /// The diary has the row's meal (queued writes too), or the server says so.
    private func planEaten(_ r: FoodPlanRow) -> Bool {
        (r.eaten ?? false) || model.eaten(r.meal)
    }

    private func planSub(_ r: FoodPlanRow) -> String {
        let meal = FoodModel.order.first { $0.key == r.meal }?.title ?? r.meal
        return "\(meal) · \(Num.int(Int(r.kcal.rounded()))) ккал" + (r.proteinG.map { " · белок \(Num.int(Int($0.rounded()))) г" } ?? "")
    }

    /// "Белок 140 г · план дня недели", "только на этот день".
    private func planNote(_ p: FoodPlanModel) -> String {
        var parts: [String] = []
        if let protein = FoodPlanModel.protein(p.rows) { parts.append("Белок \(Num.int(protein)) г") }
        if !p.rows.isEmpty {
            let w = FoodPlanModel.weekdays[FoodPlanModel.weekday(p.date) - 1]
            parts.append(p.ownDay ? "свой план на этот день" : "план на каждый \(w)")
        }
        return parts.isEmpty ? "Плана пока нет" : parts.joined(separator: " · ")
    }

    /// "Сб и Вс: 2 400 ккал" when the weekend differs from the weekdays.
    private func weekNote(_ sums: [Int]) -> String? {
        let planned = sums.filter { $0 > 0 }
        guard !planned.isEmpty else { return "Шаблонов по дням недели еще нет." }
        if Set(planned).count == 1 { return "Каждый день с планом: \(Num.int(planned[0])) ккал" }
        if Set(sums[0..<5]).count == 1, sums[5] == sums[6], sums[5] != sums[0], sums[5] > 0 {
            return "Сб и Вс: \(Num.int(sums[5])) ккал, будни: \(Num.int(sums[0])) ккал"
        }
        return nil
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
        Text("Сегодня еще ничего не записано. Нажми плюс у приема пищи и скажи, что было в тарелке.")
            .font(Typo.callout).foregroundStyle(Palette.ink2)
        mealRows
        waterRow
        scannerRow
    }

    /// The four meals of the day, each with its own plus: a breakfast can
    /// be written down in the evening.
    private var mealRows: some View {
        Card {
            ForEach(Array(day.meals.enumerated()), id: \.element.id) { i, m in
                Row(leading: m.time ?? "", title: m.title, subtitle: m.items, first: i == 0) {
                    if let k = m.kcal {
                        Text("\(Num.int(k)) ккал").font(Typo.small).foregroundStyle(Palette.ink2)
                    }
                    PlusButton { shell.open(.food, meal: m.id) }
                        .accessibilityLabel("Записать: \(m.title)")
                }
                // A meal with entries opens them to change or take out.
                .onTapGesture { if !m.names.isEmpty { meal = m } }
            }
        }
    }
}
