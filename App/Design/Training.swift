import SwiftUI

/// Picking an exercise: the library and one's own, searched by name; one's
/// own made right here when the search finds nothing that fits.
struct ExercisePicker: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let title: String
    let pick: (ExerciseItem) async -> Void

    @State private var query = ""
    @State private var mode = 0
    @State private var picking: String?

    private var library: ExerciseLibrary { shell.library }
    private var typed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: title) { dismiss() }
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.ink3)
                TextField("Упражнение, например squat", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if library.searching { ProgressView() }
            }
            .font(Typo.body).foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.l).frame(height: 48)
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            .padding(.horizontal, Space.edge).padding(.vertical, Space.s)

            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if let p = library.problem { Text(p).font(Typo.meta).foregroundStyle(Palette.alert) }
                    if !library.results.isEmpty {
                        Card {
                            ForEach(Array(library.results.enumerated()), id: \.element.id) { i, e in
                                Button { choose(e) } label: {
                                    Row(title: e.name, subtitle: ExerciseLibrary.note(e), first: i == 0) {
                                        if picking == e.id { ProgressView() } else {
                                            Image(systemName: "plus").foregroundStyle(Palette.ink2)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(picking != nil)
                            }
                        }
                    } else if !library.searching {
                        Text(typed.isEmpty ? "Библиотека пуста" : "Ничего не нашлось").font(Typo.meta)
                            .foregroundStyle(Palette.ink2)
                    }
                    if !typed.isEmpty { own }
                }
                .padding(Space.edge)
            }
        }
        .task(id: query) { await library.search(query) }
    }

    /// "Свое упражнение «…»" with how it is counted.
    private var own: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            BlockTitle(title: "Свое упражнение «\(typed)»")
            Pills(items: ExerciseLibrary.modes.map(ExerciseLibrary.modeTitle), selected: $mode)
            InkButton(title: "Завести и добавить", busy: library.busy) {
                Task {
                    if let e = await library.create(name: typed, mode: ExerciseLibrary.modes[mode]) { choose(e) }
                }
            }
            .disabled(library.busy)
        }
    }

    private func choose(_ e: ExerciseItem) {
        picking = e.id
        Task {
            await pick(e)
            picking = nil
            dismiss()
        }
    }
}

/// What the routine editor opens: a routine by id, or a new one.
struct RoutineEdit: Identifiable {
    let id: String
    let new: Bool
}

/// A routine: its name and weekday, the exercises in order with their sets,
/// reps and rest; saved whole (PUT), deleted from here too.
struct RoutineEditor: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let edit: RoutineEdit

    @State private var routine: RoutineDetail?
    @State private var day = 0
    @State private var open: UUID?
    @State private var adding = false
    @State private var sure = false

    private var library: ExerciseLibrary { shell.library }
    nonisolated static let days = ["Без дня", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: edit.new ? "Новая программа" : "Программа") { dismiss() }
            if routine == nil {
                VStack(spacing: Space.m) { Placeholder(height: 52); Placeholder(height: 52) }.padding(Space.edge)
                Spacer()
            } else {
                form
            }
        }
        .task {
            if edit.new {
                routine = RoutineDetail(id: edit.id, name: "", weekday: nil, note: "", exercises: [])
            } else {
                routine = await library.routine(edit.id)
                day = routine?.weekday ?? 0
            }
        }
        .sheet(isPresented: $adding) {
            ExercisePicker(title: "В программу") { e in
                routine?.exercises.append(.init(exerciseId: e.id, exerciseName: e.name, targetSets: 3,
                                                targetRepsMin: e.trackingMode.hasSuffix("reps") ? 8 : nil,
                                                targetRepsMax: e.trackingMode.hasSuffix("reps") ? 10 : nil,
                                                restSeconds: 120, trackingMode: e.trackingMode))
            }
            .presentationDetents([.large])
            .presentationBackground(Palette.paper)
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                FormField(prompt: "Название, например Ноги", text: Binding(
                    get: { routine?.name ?? "" }, set: { routine?.name = $0 }))
                Pills(items: Self.days, selected: $day)

                BlockTitle(title: "Упражнения", trailing: "Добавить") { adding = true }
                if let items = routine?.exercises, !items.isEmpty {
                    Card {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            row(item, at: i, of: items.count)
                        }
                    }
                } else {
                    Text("Пока пусто").font(Typo.meta).foregroundStyle(Palette.ink2)
                }

                FormSave(title: "Сохранить", ready: !(routine?.name.trimmingCharacters(in: .whitespaces).isEmpty ?? true),
                         busy: library.busy, problem: library.problem) {
                    guard var r = routine else { return }
                    r.weekday = day == 0 ? nil : day
                    Task {
                        if await library.save(r) {
                            await shell.body.reload()
                            dismiss()
                        }
                    }
                }
                if !edit.new {
                    Button(sure ? "Точно удалить программу" : "Удалить программу", role: .destructive) {
                        guard sure else { sure = true; return }
                        Task {
                            if await library.delete(routine: edit.id) {
                                await shell.body.reload()
                                dismiss()
                            }
                        }
                    }
                    .font(Typo.callout).foregroundStyle(Palette.alert).frame(minHeight: 44)
                }
            }
            .padding(Space.edge)
        }
    }

    /// An exercise of the routine; a tap opens its sets, reps and rest.
    @ViewBuilder private func row(_ item: RoutineDetail.Item, at i: Int, of count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { open = open == item.key ? nil : item.key } } label: {
                Row(title: item.exerciseName, subtitle: ExerciseLibrary.target(item), first: i == 0) {
                    Image(systemName: open == item.key ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink3)
                }
            }
            .buttonStyle(.plain)
            if open == item.key {
                VStack(spacing: Space.xs) {
                    stepper("Подходы", value(i, \.targetSets, 3), 1...20) { set(i, \.targetSets, $0) }
                    if item.trackingMode?.hasSuffix("reps") ?? true {
                        stepper("Повторы от", value(i, \.targetRepsMin, 8), 1...100) { v in
                            set(i, \.targetRepsMin, v)
                            if (routine?.exercises[i].targetRepsMax ?? v) < v { set(i, \.targetRepsMax, v) }
                        }
                        stepper("Повторы до", value(i, \.targetRepsMax, 10), 1...100) { v in
                            set(i, \.targetRepsMax, v)
                            if (routine?.exercises[i].targetRepsMin ?? v) > v { set(i, \.targetRepsMin, v) }
                        }
                    }
                    stepper("Отдых, сек", value(i, \.restSeconds, 120), 0...600, step: 15) { set(i, \.restSeconds, $0) }
                    HStack {
                        if i > 0 { small("Выше") { move(i, -1) } }
                        if i < count - 1 { small("Ниже") { move(i, 1) } }
                        Spacer()
                        small("Убрать", alert: true) {
                            withAnimation(.snappy) { _ = routine?.exercises.remove(at: i) }
                        }
                    }
                }
                .padding(.bottom, Space.m)
            }
        }
    }

    private func value(_ i: Int, _ key: WritableKeyPath<RoutineDetail.Item, Int?>, _ fallback: Int) -> Int {
        routine?.exercises[i][keyPath: key] ?? fallback
    }

    private func set(_ i: Int, _ key: WritableKeyPath<RoutineDetail.Item, Int?>, _ v: Int) {
        routine?.exercises[i][keyPath: key] = v
    }

    private func move(_ i: Int, _ by: Int) {
        guard var list = routine?.exercises else { return }
        list.swapAt(i, i + by)
        withAnimation(.snappy) { routine?.exercises = list }
    }

    private func stepper(_ title: String, _ value: Int, _ range: ClosedRange<Int>, step: Int = 1,
                         _ change: @escaping (Int) -> Void) -> some View {
        Stepper(value: Binding(get: { value }, set: change), in: range, step: step) {
            HStack {
                Text(title).font(Typo.callout).foregroundStyle(Palette.ink2)
                Spacer()
                Text("\(value)").font(Typo.row).foregroundStyle(Palette.ink).monospacedDigit()
            }
        }
        .frame(minHeight: 44)
    }

    private func small(_ title: String, alert: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(Typo.meta.weight(.semibold)).foregroundStyle(alert ? Palette.alert : Palette.ink)
            .frame(minWidth: 44, minHeight: 44)
    }
}
