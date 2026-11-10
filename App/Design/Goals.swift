import SwiftUI

/// Goals over the tab: each active goal with where it stands, its bar and its
/// pace; a tap opens its card.
struct GoalsScreen: View {
    @Environment(Shell.self) private var shell
    @State private var open: GoalItem?

    private var model: GoalsModel { shell.goals }

    var body: some View {
        Page(title: "Цели", note: model.goals.isEmpty ? nil : "\(model.goals.count)",
             back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                ForEach(0..<3, id: \.self) { _ in Placeholder(height: 96) }
            default:
                if model.goals.isEmpty {
                    EmptyBlock(text: "Активных целей нет. Цель может быть числом, шагами, счетчиком или ответом да или нет к сроку.",
                               action: "Цель") { shell.goalNew = true }
                } else {
                    ForEach(model.goals) { g in
                        Button { open = g } label: { GoalTile(goal: g) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .task { await model.reload() }
        .sheet(item: $open) { g in
            GoalCard(goal: model.goals.first { $0.id == g.id } ?? g)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }
}

/// A goal in the list: the title, where it stands, the bar, the pace.
struct GoalTile: View {
    let goal: GoalItem

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(goal.title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Space.s)
                if let p = goal.progress.progress {
                    Text("\(Int((p * 100).rounded()))%").font(Typo.row).foregroundStyle(Palette.ink)
                }
            }
            if let s = GoalsModel.standing(goal) {
                Text(s).font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            if let p = goal.progress.progress {
                Progress(value: p, tint: Palette.ink)
            }
            Text(GoalsModel.pace(goal)).font(Typo.meta)
                .foregroundStyle(goal.progress.pace == "behind" || goal.progress.pace == "failed" ? Palette.alert : Palette.ink2)
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// A goal open: why, the check-in of a number goal, its milestones and tasks.
struct GoalCard: View {
    @Environment(Shell.self) private var shell
    let goal: GoalItem
    @State private var value = ""
    @FocusState private var typing: Bool

    private var model: GoalsModel { shell.goals }
    private var detail: GoalDetail? { model.details[goal.id] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text(goal.title).font(Typo.section).foregroundStyle(Palette.ink)
                if !goal.why.isEmpty {
                    Text(goal.why).font(Typo.callout).foregroundStyle(Palette.ink2)
                }
                GoalTile(goal: goal)
                    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.line, lineWidth: 1))
                Text("до \(Words.dayLabel(goal.due))").font(Typo.meta).foregroundStyle(Palette.ink2)

                if goal.kind == "number" { checkin }

                if let d = detail {
                    if !d.milestones.isEmpty {
                        BlockTitle(title: "Вехи")
                        Card {
                            ForEach(Array(d.milestones.enumerated()), id: \.element.id) { i, m in
                                Row(title: m.label, subtitle: Words.dayLabel(m.date), first: i == 0) { EmptyView() }
                            }
                        }
                    }
                    ForEach(d.sections.sorted { $0.position < $1.position }) { s in
                        if !s.tasks.isEmpty { tasks(s.name, s.tasks) }
                    }
                    if !d.tasks.isEmpty { tasks(d.sections.isEmpty ? "Задачи" : "Без раздела", d.tasks) }
                    if goal.kind == "number" && !d.checkins.isEmpty {
                        BlockTitle(title: "Отметки")
                        Card {
                            ForEach(Array(d.checkins.suffix(6).reversed().enumerated()), id: \.element.id) { i, c in
                                Row(leading: nil, title: Num.trim(c.value) + (goal.unit.isEmpty ? "" : " " + goal.unit),
                                    subtitle: c.note.isEmpty ? nil : c.note, first: i == 0) {
                                    Text(Words.dayLabel(c.date)).font(Typo.meta).foregroundStyle(Palette.ink2)
                                }
                            }
                        }
                    }
                } else {
                    Placeholder(height: 52)
                }
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
        .task { await model.open(goal) }
    }

    /// Today's value of a number goal.
    private var checkin: some View {
        HStack(spacing: Space.s) {
            TextField("Сегодня, \(goal.unit.isEmpty ? "значение" : goal.unit)", text: $value)
                .keyboardType(.decimalPad)
                .focused($typing)
                .font(Typo.row).foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.l).frame(height: 52)
                .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            Button("Отметить") {
                guard let v = Double(value.replacingOccurrences(of: ",", with: ".")) else { return }
                withAnimation(.snappy) { model.checkin(goal, value: v) }
                value = ""
                typing = false
            }
            .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.onInk)
            .padding(.horizontal, Space.l).frame(height: 52)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            .disabled(Double(value.replacingOccurrences(of: ",", with: ".")) == nil)
        }
    }

    @ViewBuilder private func tasks(_ title: String, _ items: [TaskItem]) -> some View {
        BlockTitle(title: title, trailing: "\(items.filter(\.done).count) из \(items.count)")
        Card {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, t in
                TaskRow(task: t, first: i == 0, toggle: { withAnimation(.snappy) { model.toggle(t, of: goal) } },
                        open: {})
            }
        }
    }
}
