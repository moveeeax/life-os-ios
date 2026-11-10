import SwiftUI

/// The meal plan edited: the rows of a weekday's template (every such
/// weekday) or of this one day only. Saved straight to the server.
struct PlanSheet: View {
    let date: String
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    /// A row as typed.
    struct Line: Identifiable {
        let id = UUID()
        var time = ""
        var title = ""
        var kcal = ""
        var protein = ""
        var meal = 0
    }

    @State private var lines: [Line] = []
    /// 0: every such weekday (the template); 1: this day only.
    @State private var scope = 0
    @State private var filled = false

    private var plan: FoodPlanModel { shell.food.plan }
    private var weekday: Int { FoodPlanModel.weekday(date) }
    private static let meals = FoodModel.order

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "План питания") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Pills(items: ["Каждый \(FoodPlanModel.weekdays[weekday - 1])", "Только этот день"],
                          selected: $scope)
                    ForEach($lines) { $line in
                        editor($line)
                    }
                    Button {
                        lines.append(Line(time: "", meal: lines.count < Self.meals.count ? lines.count : 2))
                    } label: {
                        Label("Добавить прием", systemImage: "plus").font(Typo.callout.weight(.semibold))
                            .foregroundStyle(Palette.ink).frame(minHeight: Radius.tap)
                    }
                    .buttonStyle(.plain)
                    if scope == 1, plan.ownDay {
                        Button("Вернуть план дня недели") {
                            Task { await plan.useTemplate(date: date); dismiss() }
                        }
                        .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink).frame(minHeight: Radius.tap)
                    }
                    if let bad = invalid {
                        Text(bad).font(Typo.meta).foregroundStyle(Palette.alert)
                    }
                    FormSave(title: "Сохранить", ready: invalid == nil, busy: plan.busy, problem: plan.problem) {
                        Task {
                            if await plan.save(rows, weekday: scope == 0 ? weekday : nil, date: date) { dismiss() }
                        }
                    }
                }
                .padding(Space.edge)
            }
        }
        .onAppear(perform: fill)
    }

    @ViewBuilder private func editor(_ line: Binding<Line>) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                FormField(prompt: "8:30", text: line.time, keyboard: .numbersAndPunctuation)
                    .frame(width: 84)
                    .accessibilityLabel("Время")
                FormField(prompt: "Что едим", text: line.title)
                Button {
                    lines.removeAll { $0.id == line.wrappedValue.id }
                } label: {
                    Image(systemName: "trash").foregroundStyle(Palette.alert)
                        .frame(width: Radius.tap, height: Radius.tap)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Убрать прием")
            }
            HStack(spacing: Space.s) {
                FormNumber(title: "Ккал", unit: "", text: line.kcal, keyboard: .numberPad)
                FormNumber(title: "Белок", unit: "г", text: line.protein, keyboard: .numberPad)
            }
            Pills(items: Self.meals.map(\.title), selected: line.meal)
        }
        .padding(.bottom, Space.m)
    }

    /// What blocks saving, in a line; nil when every row is whole.
    private var invalid: String? {
        Self.problem(lines)
    }

    nonisolated static func problem(_ lines: [Line]) -> String? {
        for l in lines {
            if FoodPlanModel.time(l.time) == nil { return "Время пишется как 8:30." }
            if l.title.trimmingCharacters(in: .whitespaces).isEmpty { return "У приема нужно название." }
            guard let k = number(l.kcal), (0...10_000).contains(k) else { return "Калории от 0 до 10 000." }
            if !l.protein.isEmpty, number(l.protein) == nil { return "Белок числом, в граммах." }
        }
        return nil
    }

    private var rows: [FoodPlanRow] { Self.rows(lines) }

    nonisolated static func rows(_ lines: [Line]) -> [FoodPlanRow] {
        lines.compactMap { l in
            guard let t = FoodPlanModel.time(l.time), let k = number(l.kcal) else { return nil }
            return FoodPlanRow(time: t, title: l.title.trimmingCharacters(in: .whitespaces), kcal: k,
                               proteinG: number(l.protein), meal: meals[min(l.meal, meals.count - 1)].key, eaten: nil)
        }
        .sorted { $0.time < $1.time }
    }

    nonisolated private static func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace })
    }

    private func fill() {
        guard !filled else { return }
        filled = true
        scope = plan.ownDay ? 1 : 0
        lines = plan.rows.map { r in
            Line(time: FoodPlanModel.clock(r.time), title: r.title, kcal: Num.trim(r.kcal),
                 protein: r.proteinG.map(Num.trim) ?? "",
                 meal: Self.meals.firstIndex { $0.key == r.meal } ?? 2)
        }
        if lines.isEmpty { lines = [Line(time: "8:30", meal: 0)] }
    }
}
