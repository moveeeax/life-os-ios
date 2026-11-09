import SwiftUI

/// Tasks over the tab: the inbox of thoughts on top, then the agenda by its
/// lists. A circle closes a task, a tap on the row opens its card. New tasks
/// come from the knob ("Задача+"), through the input sheet's parse.
struct TasksScreen: View {
    @Environment(Shell.self) private var shell
    @State private var thought = ""
    @State private var open: TaskItem?
    @FocusState private var typing: Bool

    private var model: TasksModel { shell.tasks }
    private var d: TasksModel.Snapshot { model.day }

    var body: some View {
        Page(title: "Задачи", note: shell.demo ? "Пн, 9 нояб." : Day.label(), back: close) {
            switch shell.load {
            case .loading: loading
            default: content
            }
        }
        .task { await model.reload() }
        .sheet(item: $open) { t in
            TaskCard(task: d.task(t.id) ?? t)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    private func close() { withAnimation(.snappy) { shell.place = nil } }

    @ViewBuilder private var content: some View {
        inbox

        if d.open.isEmpty && d.done.isEmpty {
            EmptyBlock(text: "Открытых задач нет. Новая через кнопку «Задача+» или из входящего.",
                       action: "Задача") { shell.open(.task) }
        }
        list("Просрочено", d.late, alert: true)
        list("Сегодня", d.today)
        list("Скоро", d.soon)
        list("Позже", d.later)
        list("Когда-нибудь", d.someday)
        list("Сделано сегодня", d.done)
    }

    // MARK: Inbox

    /// A thought in one line, kept for later; each can become a task or go
    /// to the archive.
    @ViewBuilder private var inbox: some View {
        BlockTitle(title: "Входящее", trailing: d.inbox.isEmpty ? nil : "\(d.inbox.count)")
        HStack(spacing: Space.s) {
            TextField("Мысль на потом", text: $thought)
                .font(Typo.body).foregroundStyle(Palette.ink)
                .focused($typing)
                .submitLabel(.done)
                .onSubmit(keep)
            if !thought.trimmingCharacters(in: .whitespaces).isEmpty {
                Button(action: keep) {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Palette.onInk)
                        .frame(width: 32, height: 32).background(Palette.ink, in: Circle())
                        .frame(width: Radius.tap, height: Radius.tap)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Во входящее")
            }
        }
        .padding(.leading, Space.l).padding(.trailing, Space.xs)
        .frame(minHeight: 52)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))

        if !d.inbox.isEmpty {
            Card {
                ForEach(Array(d.inbox.enumerated()), id: \.element.id) { i, n in
                    Row(title: n.text, first: i == 0) {
                        icon("arrow.turn.down.right", "Сделать задачей") { toTask(n) }
                        icon("archivebox", "В архив") { withAnimation(.snappy) { model.archive(n) } }
                    }
                }
            }
        }
    }

    private func keep() {
        withAnimation(.snappy) { model.addToInbox(thought) }
        thought = ""
    }

    /// The thought into the input sheet as a task to parse; it leaves the
    /// inbox once the task is there.
    private func toTask(_ n: InboxNote) {
        shell.open(.task)
        shell.input?.text = n.text
        shell.input?.onSaved = { [weak model] in model?.archive(n) }
    }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.ink2)
                .frame(width: Radius.tap, height: Radius.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Lists

    @ViewBuilder private func list(_ title: String, _ items: [TaskItem], alert: Bool = false) -> some View {
        if !items.isEmpty {
            BlockTitle(title: title, trailing: "\(items.count)")
            Card {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, t in
                    TaskRow(task: t, today: model.date, first: i == 0, late: alert,
                            toggle: { withAnimation(.snappy) { model.toggle(t) } },
                            open: { open = t })
                }
            }
        }
    }

    @ViewBuilder private var loading: some View {
        Placeholder(height: 52)
        Card {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: Space.m) { Placeholder(width: 24, height: 24); Placeholder(width: 180); Spacer() }
                    .frame(height: 52)
            }
        }
    }
}

/// A task in a list: the circle that closes it, the title, and under it what
/// is known (time, day, next step, project, repeat).
struct TaskRow: View {
    let task: TaskItem
    var today = Day.string()
    var first = false
    var late = false
    let toggle: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Button(action: toggle) {
                Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(task.done ? Palette.ink : Palette.ink3)
                    .frame(width: Radius.tap, height: Radius.tap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.done ? "Вернуть в работу" : "Сделано")
            .padding(.leading, -Space.s)

            Button(action: open) {
                HStack(spacing: Space.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title).font(Typo.body)
                            .foregroundStyle(task.done ? Palette.ink2 : Palette.ink)
                            .strikethrough(task.done, color: Palette.ink3)
                            .multilineTextAlignment(.leading)
                        if let sub = TaskRow.subtitle(task, today: today) {
                            Text(sub).font(Typo.meta).foregroundStyle(late ? Palette.alert : Palette.ink2)
                                .lineLimit(2).multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                    if task.repeat != nil {
                        Image(systemName: "repeat").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 52)
        .overlay(alignment: .top) {
            if !first { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
    }

    /// "11:00 · Позвонить в «Номад» · AWS SAA": the time or the day (when not
    /// today), the next step, the project or goal.
    nonisolated static func subtitle(_ t: TaskItem, today: String = Day.string()) -> String? {
        var parts: [String] = []
        if let due = t.due, !t.done {
            let day = due == today ? nil : Words.dayLabel(due, today: today)
            let time = t.dueTime.map(Day.clock)
            let when = [day, time].compactMap { $0 }.joined(separator: ", ")
            if !when.isEmpty { parts.append(when) }
        }
        if !t.nextStep.isEmpty { parts.append(t.nextStep) }
        if let p = t.projectTitle ?? t.goalTitle { parts.append(p) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// A task's card: the title, the next step, the note and the day, saved in
/// one tap; delete below.
struct TaskCard: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let task: TaskItem

    @State private var title = ""
    @State private var next = ""
    @State private var note = ""
    @State private var dated = false
    @State private var due = Date.now
    @State private var sure = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                TextField("Задача", text: $title, axis: .vertical)
                    .font(Typo.section).foregroundStyle(Palette.ink)

                field("Следующий шаг", $next)
                field("Заметка", $note)

                HStack {
                    Toggle(isOn: $dated.animation(.snappy)) {
                        Text("Срок").font(Typo.callout).foregroundStyle(Palette.ink)
                    }
                    .tint(Palette.ink)
                }
                .frame(minHeight: 44)
                if dated {
                    DatePicker("День", selection: $due, displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                        .font(Typo.callout).foregroundStyle(Palette.ink)
                }

                if let p = task.projectTitle ?? task.goalTitle {
                    Text(p).font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                if task.repeat != nil {
                    Label("Повторяется: закрытие создаст следующую", systemImage: "repeat")
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }

                InkButton(title: "Сохранить") {
                    shell.tasks.edit(task, title: title, nextStep: next, note: note,
                                     due: dated ? Day.string(from: due) : nil)
                    dismiss()
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)

                Button(sure ? "Удалить насовсем" : "Удалить") {
                    if sure {
                        shell.tasks.delete(task)
                        dismiss()
                    } else {
                        withAnimation(.snappy) { sure = true }
                    }
                }
                .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.alert)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
        .onAppear {
            title = task.title
            next = task.nextStep
            note = task.note
            dated = task.due != nil
            due = task.due.flatMap(Day.date) ?? .now
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Typo.meta).foregroundStyle(Palette.ink2)
            TextField("", text: text, axis: .vertical)
                .font(Typo.body).foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.m).padding(.vertical, Space.m)
                .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        }
    }
}
