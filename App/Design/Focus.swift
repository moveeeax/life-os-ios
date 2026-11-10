import SwiftUI

/// Today's focus block: the one thing of the day with its tick, the day's
/// line, and a focus session to time.
struct FocusBlock: View {
    @Environment(Shell.self) private var shell
    @State private var choosing = false
    @State private var note = ""
    @FocusState private var writing: Bool

    private var model: FocusModel { shell.focus }

    var body: some View {
        BlockTitle(title: "Фокус дня")
        Card {
            focusRow
            noteRow
            sessionRow
        }
        .onAppear { note = model.note }
        .onChange(of: model.note) { _, n in if !writing { note = n } }
        .onChange(of: writing) { _, on in if !on { model.saveNote(note) } }
        .sheet(isPresented: $choosing) {
            FocusSheet()
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    @ViewBuilder private var focusRow: some View {
        if let f = model.focus {
            HStack(spacing: Space.s) {
                Button { withAnimation(.snappy) { model.toggleDone() } } label: {
                    Image(systemName: f.done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(f.done ? Palette.ink : Palette.ink3)
                        .frame(width: Radius.tap, height: Radius.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(f.done ? "Вернуть фокус" : "Фокус сделан")
                .disabled(f.missing == true)
                // The circle on the card's text edge; its hit area spills left.
                .padding(.leading, -11)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(f)).font(Typo.bodyStrong).foregroundStyle(f.done ? Palette.ink2 : Palette.ink)
                        .strikethrough(f.done)
                    if let sub = subtitle(f) {
                        Text(sub).font(Typo.meta).foregroundStyle(f.missing == true ? Palette.alert : Palette.ink2)
                    }
                }
                Spacer(minLength: Space.s)
                Menu {
                    Button("Сменить", systemImage: "arrow.triangle.2.circlepath") { choosing = true }
                    Button("Снять", systemImage: "xmark", role: .destructive) {
                        withAnimation(.snappy) { model.clear() }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink2)
                        .frame(width: Radius.tap, height: Radius.tap)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Фокус: действия")
            }
            .padding(.vertical, Space.xs)
            .frame(minHeight: 52)
        } else {
            Button { choosing = true } label: {
                Row(title: "Выбрать фокус", subtitle: "Одно главное дело на сегодня", first: true) {
                    PlusButton { choosing = true }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var noteRow: some View {
        TextField("Заметка дня: одна строка о том, как он идет", text: $note, axis: .vertical)
            .focused($writing)
            .submitLabel(.done)
            .onSubmit { writing = false }
            .font(Typo.body).foregroundStyle(Palette.ink)
            .padding(.vertical, Space.m)
            .frame(minHeight: 52, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    private var sessionRow: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                if let from = model.started {
                    TimelineView(.periodic(from: from, by: 1)) { ctx in
                        Text(FocusModel.clock(Int(ctx.date.timeIntervalSince(from))))
                            .font(Typo.number(22)).foregroundStyle(Palette.ink).monospacedDigit()
                    }
                } else {
                    Text("Фокус-сессия").font(Typo.body).foregroundStyle(Palette.ink)
                }
                if let s = model.stats {
                    Text("за неделю " + FocusModel.minutes(s.weekMinutes)).font(Typo.meta).foregroundStyle(Palette.ink2)
                }
            }
            Spacer()
            Button(model.started == nil ? "Старт" : "Стоп") {
                withAnimation(.snappy) {
                    if model.started == nil {
                        model.start()
                    } else {
                        model.stop(label: model.focus.map(title))
                    }
                }
            }
            .font(Typo.meta.weight(.semibold))
            .foregroundStyle(model.started == nil ? Palette.ink : Palette.onInk)
            .padding(.horizontal, 16).frame(height: 36)
            .background(model.started == nil ? Palette.fog : Palette.ink, in: Capsule())
            .frame(minHeight: 44)
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    /// The focus in words: its line, or the task's or goal's title.
    private func title(_ f: DayFocus) -> String {
        switch f.kind {
        case "task":
            let all = shell.tasks.day.open + shell.tasks.day.done
            return all.first { $0.id == f.refId }?.title ?? f.text ?? "Задача"
        case "goal":
            return shell.goals.goals.first { $0.id == f.refId }?.title ?? f.text ?? "Цель"
        default:
            return f.text ?? ""
        }
    }

    private func subtitle(_ f: DayFocus) -> String? {
        if f.missing == true { return f.kind == "task" ? "Задачи больше нет" : "Цели больше нет" }
        switch f.kind {
        case "task": return f.done ? "задача закрыта" : "задача"
        case "goal": return "цель"
        default: return nil
        }
    }
}

/// Choosing the focus: a line of one's own, a task of today, a goal.
struct FocusSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var model: FocusModel { shell.focus }
    private var tasks: [TaskItem] { (shell.tasks.day.late + shell.tasks.day.today).filter { !$0.done } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Фокус дня") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(spacing: Space.s) {
                        TextField("Своими словами", text: $text)
                            .submitLabel(.done)
                            .onSubmit(setText)
                            .font(Typo.body).foregroundStyle(Palette.ink)
                            .padding(.horizontal, Space.l).frame(height: 52)
                            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                        if !text.trimmingCharacters(in: .whitespaces).isEmpty { PlusButton(action: setText) }
                    }

                    if !tasks.isEmpty {
                        BlockTitle(title: "Задачи на сегодня")
                        Card {
                            ForEach(Array(tasks.enumerated()), id: \.element.id) { i, t in
                                Button { pick("task", t.id, nil) } label: {
                                    Row(title: t.title, subtitle: TaskRow.subtitle(t, today: model.date), first: i == 0) {
                                        EmptyView()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !shell.goals.goals.isEmpty {
                        BlockTitle(title: "Цели")
                        Card {
                            ForEach(Array(shell.goals.goals.enumerated()), id: \.element.id) { i, g in
                                Button { pick("goal", g.id, nil) } label: {
                                    Row(title: g.title, subtitle: GoalsModel.pace(g), first: i == 0) { EmptyView() }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(Space.edge)
            }
        }
        .task {
            async let a: Void = shell.tasks.reload()
            async let b: Void = shell.goals.reload()
            _ = await (a, b)
        }
    }

    private func setText() {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        pick("text", nil, String(line.prefix(200)))
    }

    private func pick(_ kind: String, _ ref: String?, _ line: String?) {
        withAnimation(.snappy) { model.set(kind: kind, ref: ref, text: line) }
        dismiss()
    }
}
