import SwiftUI

/// The daily steps goal: one's own number, or back to the habit's goal or
/// the default. Saved straight to the server (PUT fitness/goals).
struct StepsGoalSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var busy = false
    @State private var problem: String?

    private var body_: BodyModel { shell.body }
    /// What applies without one's own goal.
    private var fallback: String {
        body_.stepsHabitGoal.map { "цель привычки, \(Num.int($0))" } ?? "по умолчанию \(Num.int(BodyModel.stepsGoal))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Цель шагов") { dismiss() }
            VStack(alignment: .leading, spacing: Space.l) {
                FormNumber(title: "Шагов в день", unit: "", text: $typed, keyboard: .numberPad)
                if !typed.isEmpty, BodyModel.stepsGoal(typed: typed) == nil {
                    Text("От 1 000 до 100 000.").font(Typo.meta).foregroundStyle(Palette.alert)
                }
                FormSave(title: "Сохранить", ready: BodyModel.stepsGoal(typed: typed) != nil, busy: busy,
                         problem: problem) {
                    save(BodyModel.stepsGoal(typed: typed))
                }
                if body_.stepsOwnGoal != nil {
                    Button("Без своей цели: " + fallback) { save(nil) }
                        .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink).frame(minHeight: Radius.tap)
                }
            }
            .padding(Space.edge)
            Spacer()
        }
        .onAppear { if typed.isEmpty { typed = String(body_.stepsTarget) } }
    }

    private func save(_ steps: Int?) {
        busy = true
        Task {
            problem = await body_.saveStepsGoal(steps)
            busy = false
            if problem == nil { dismiss() }
        }
    }
}
