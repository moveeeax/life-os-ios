import SwiftUI

/// The workout in the moment: readiness on top, the exercise at hand big, its
/// sets as rows; "as last time" logs the next set in one tap, and the rest
/// timer starts by itself after each set.
struct WorkoutScreen: View {
    @Environment(Shell.self) private var shell
    /// The exercise whose "Иначе" is open, with the weight and reps in it.
    @State private var other: WorkoutModel.Row.ID?
    @State private var otherKg: Double = 0
    @State private var otherReps = 0
    @State private var finishFailed = false
    @State private var adding = UserDefaults.standard.bool(forKey: "addexercise")

    private var model: WorkoutModel { shell.training }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.m) {
                    Button { withAnimation(.snappy) { shell.workout = false } } label: {
                        Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: Radius.tap, height: Radius.tap)
                            .background(Palette.paper, in: Circle())
                    }
                    .buttonStyle(.plain)
                    TimelineView(.everyMinute) { t in
                        let h = model.header(at: t.date)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(h.name.isEmpty ? "Тренировка" : h.name).font(Typo.title).foregroundStyle(Palette.ink)
                            Text(finishFailed ? "Нужна сеть, чтобы закончить" : h.note)
                                .font(Typo.meta).foregroundStyle(Palette.ink2)
                        }
                    }
                    Spacer()
                    if model.running {
                        Button(action: finish) {
                            Text("Закончить").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                                .padding(.horizontal, 14).frame(height: 40)
                                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let reason = shell.refused {
                    RefusedStrip(reason: reason) { withAnimation(.snappy) { shell.dismissRefused() } }
                }

                if let r = model.readiness { readiness(r) }

                if model.restLeft > 0 { restBar }

                if model.running && model.exercises.isEmpty {
                    EmptyBlock(text: "В тренировке пока нет упражнений.", action: "Добавить") { adding = true }
                } else if !model.running {
                    if model.phase == .loading {
                        VStack(alignment: .leading, spacing: Space.m) {
                            Placeholder(width: 180, height: 18)
                            Placeholder(height: 44)
                            Placeholder(height: 44)
                        }
                    } else {
                        EmptyBlock(text: model.problem ?? "Тренировка не идет", action: "Начать") {
                            shell.startWorkout(routineId: shell.body.week.todayRoutine?.id)
                        }
                    }
                }

                ForEach(model.exercises) { e in
                    exercise(e)
                        .contextMenu {
                            Button("Убрать из тренировки", systemImage: "minus.circle", role: .destructive) {
                                Task { await model.remove(exercise: e.id) }
                            }
                        }
                }

                if model.running && !model.exercises.isEmpty {
                    Button { adding = true } label: {
                        Label("Добавить упражнение", systemImage: "plus")
                            .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.edge)
            .padding(.top, Space.s)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .background(Palette.fog)
        .onChange(of: model.endedElsewhere) { _, _ in withAnimation(.snappy) { shell.workout = false } }
        .sheet(isPresented: $adding) {
            ExercisePicker(title: "В тренировку") { e in
                try? await model.add(exercise: e)
            }
            .presentationDetents([.large])
            .presentationCornerRadius(Radius.sheet)
            .presentationDragIndicator(.visible)
            .presentationBackground(Palette.paper)
        }
    }

    private func finish() {
        Task {
            do {
                finishFailed = false
                try await shell.finishWorkout()
            } catch {
                finishFailed = true
            }
        }
    }

    private func readiness(_ r: BodyModel.Readiness) -> some View {
        HStack(alignment: .center, spacing: Space.m) {
            Text(r.score.map(String.init) ?? "—").font(Typo.number(34)).foregroundStyle(Palette.ink)
            VStack(alignment: .leading, spacing: 4) {
                Text("Готовность: " + r.words).font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                Text(r.caption).font(Typo.meta).foregroundStyle(Palette.ink2)
                Progress(value: Double(r.score ?? 0) / 100, tint: Palette.body)
            }
        }
    }

    /// The rest counts down by itself; a tap skips it.
    private var restBar: some View {
        let left = model.restLeft, total = max(model.restTotal, 1)
        return HStack(spacing: Space.m) {
            Image(systemName: "timer").font(.system(size: 18, weight: .semibold))
            Text("Отдых").font(Typo.callout)
            Text(String(format: "%d:%02d", left / 60, left % 60)).font(Typo.number(22))
            Spacer()
            Text(String(format: "из %d:%02d", total / 60, total % 60)).font(Typo.meta).foregroundStyle(Palette.onInk.opacity(0.7))
            Button { withAnimation { model.skipRest() } } label: {
                Text("Пропустить").font(Typo.meta.weight(.semibold)).hitArea()
            }
        }
        .foregroundStyle(Palette.onInk)
        .padding(.horizontal, Space.l).frame(height: 56)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            GeometryReader { g in
                Capsule().fill(Palette.body).frame(width: g.size.width * CGFloat(left) / CGFloat(total), height: 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.horizontal, Space.l).padding(.bottom, 6)
        }
    }

    /// "80 × 8", "× 12" without a weight.
    private func piece(_ kg: Double?, _ reps: Int?) -> String {
        (kg.map { Num.trim($0) + " " } ?? "") + "× \(reps ?? 0)"
    }

    private func exercise(_ e: WorkoutModel.Row) -> some View {
        let next = e.next
        let current = e.id == model.current
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(e.title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Spacer()
                Text("\(e.sets.filter(\.done).count)/\(e.sets.count)").font(Typo.small).foregroundStyle(Palette.ink2)
            }
            .padding(.top, Space.m)
            Text(e.last).font(Typo.meta).foregroundStyle(Palette.ink2).padding(.bottom, Space.s)

            ForEach(Array(e.sets.enumerated()), id: \.element.id) { s, set in
                HStack(spacing: Space.m) {
                    Text("\(s + 1)").font(Typo.small).foregroundStyle(Palette.ink3).frame(width: 18)
                    Text(set.weightKg.map { Num.trim($0) + " кг" } ?? "свой вес").font(Typo.row)
                        .frame(width: 70, alignment: .leading)
                    Text("× \(set.reps ?? 0)").font(Typo.row)
                    Spacer()
                    if set.done {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(Palette.body)
                    } else if set.id == next?.id {
                        Image(systemName: "circle").font(.system(size: 24)).foregroundStyle(Palette.ink3)
                    }
                }
                .foregroundStyle(set.done ? Palette.ink2 : Palette.ink)
                .frame(height: 44)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            }

            if let next, current {
                HStack(spacing: Space.s) {
                    Button {
                        withAnimation(.snappy) { other = nil; model.logNext(exercise: e.id) }
                    } label: {
                        Text("Как в прошлый раз · " + piece(next.weightKg, next.reps))
                            .font(Typo.callout.weight(.semibold))
                            .foregroundStyle(Palette.onInk)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Palette.ink, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    Button {
                        withAnimation(.snappy) {
                            if other == e.id { other = nil; return }
                            other = e.id
                            otherKg = next.weightKg ?? 0
                            otherReps = next.reps ?? 0
                        }
                    } label: {
                        Text("Иначе").font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                            .frame(width: 84, height: 54)
                            .overlay(RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                                .strokeBorder(Palette.ink, lineWidth: 1.5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, Space.m)
                .padding(.bottom, other == e.id ? Space.s : Space.m)

                if other == e.id { otherRow(e) }
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.xs)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .onTapGesture { withAnimation(.snappy) { model.choose(e.id) } }
        .opacity(current || next == nil ? 1 : 0.75)
    }

    /// "Иначе": the weight by 2,5 kg and the reps by one, then "Готово".
    private func otherRow(_ e: WorkoutModel.Row) -> some View {
        HStack(spacing: Space.s) {
            stepper(Num.trim(otherKg) + " кг", minus: { otherKg = max(0, otherKg - 2.5) }, plus: { otherKg += 2.5 })
            stepper("× \(otherReps)", minus: { otherReps = max(0, otherReps - 1) }, plus: { otherReps += 1 })
            Spacer(minLength: 0)
            Button {
                withAnimation(.snappy) {
                    model.log(exercise: e.id, weightKg: otherKg > 0 ? otherKg : nil, reps: otherReps)
                    other = nil
                }
            } label: {
                Text("Готово").font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.onInk)
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(Palette.ink, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, Space.m)
        .transition(.opacity)
    }

    private func stepper(_ value: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Button(action: minus) {
                Image(systemName: "minus").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            Text(value).font(Typo.row).monospacedDigit().lineLimit(1).fixedSize()
            Button(action: plus) {
                Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Palette.ink)
        .frame(height: 44)
        .overlay(RoundedRectangle(cornerRadius: Radius.button, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}
