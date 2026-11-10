import SwiftUI

/// Learning over the tab: LeetCode solved, the courses, and the notes of the
/// learning topics; a topic's "все" opens Notes on it.
struct LearningScreen: View {
    @Environment(Shell.self) private var shell
    @State private var open: ProjectItem?

    private var model: ProjectsModel { shell.projects }

    var body: some View {
        Page(title: "Учеба", back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                Placeholder(height: 70); Placeholder(height: 110); Placeholder(height: 110)
            default:
                content
            }
        }
        .task {
            async let a: Void = model.reload()
            async let b: Void = shell.notes.reload()
            _ = await (a, b)
        }
        .sheet(item: $open) { p in
            ProjectCard(project: model.items.first { $0.id == p.id } ?? p)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    @ViewBuilder private var content: some View {
        if let lc = model.leetcode, let total = lc.total {
            Ledger {
                Figure(value: Num.int(total), caption: "LeetCode, решено")
                Figure(value: [lc.easy, lc.medium, lc.hard].map { $0.map(String.init) ?? "–" }
                    .joined(separator: " · "), caption: "легкие · средние · сложные")
            }
        }

        BlockTitle(title: "Курсы")
        if model.courses.isEmpty {
            Text("Курсов пока нет").font(Typo.meta).foregroundStyle(Palette.ink2)
        }
        ForEach(model.courses) { c in
            Button { open = c } label: { ProjectTile(project: c, today: model.date) }.buttonStyle(.plain)
        }

        ForEach(ProjectsModel.learningTopics, id: \.self) { topic in
            let list = shell.notes.notes.filter { $0.topic == topic }
            if !list.isEmpty {
                BlockTitle(title: ProjectsModel.topicTitle(topic), trailing: "все \(list.count)") {
                    shell.notesTopic = topic
                    withAnimation(.snappy) { shell.place = .notes }
                }
                Card {
                    ForEach(Array(list.prefix(3).enumerated()), id: \.element.id) { i, n in
                        Button { shell.noteEditor = NoteEditor(note: n) } label: {
                            NoteRow(note: n, first: i == 0)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// Projects over the tab: active first, then paused and done.
struct ProjectsScreen: View {
    @Environment(Shell.self) private var shell
    @State private var open: ProjectItem?

    private var model: ProjectsModel { shell.projects }

    var body: some View {
        Page(title: "Проекты", note: model.projects.isEmpty ? nil : "\(model.projects.count)",
             back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                ForEach(0..<3, id: \.self) { _ in Placeholder(height: 96) }
            default:
                if model.projects.isEmpty {
                    EmptyBlock(text: "Проектов пока нет. Проект собирает задачи под одной целью и считает, сколько сделано.")
                } else {
                    ForEach(ProjectsModel.projectStatuses, id: \.self) { status in
                        let list = model.projects.filter { $0.status == status }
                        if !list.isEmpty {
                            if status != "active" { BlockTitle(title: ProjectsModel.statusTitle(status)) }
                            ForEach(list) { p in
                                Button { open = p } label: { ProjectTile(project: p, today: model.date) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .task { await model.reload() }
        .sheet(item: $open) { p in
            ProjectCard(project: model.items.first { $0.id == p.id } ?? p)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }
}

/// A project or a course in a list: name, status, the line, the bar, the
/// next step.
struct ProjectTile: View {
    let project: ProjectItem
    let today: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(project.name).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Space.s)
                if let p = project.progress {
                    Text("\(p)%").font(Typo.row).foregroundStyle(Palette.ink)
                } else {
                    Text(ProjectsModel.statusTitle(project.status)).font(Typo.meta).foregroundStyle(Palette.ink2)
                }
            }
            let note = ProjectsModel.note(project, today: today)
            if !note.isEmpty { Text(note).font(Typo.meta).foregroundStyle(late ? Palette.alert : Palette.ink2) }
            if let p = project.progress { Progress(value: Double(p) / 100, tint: Palette.ink) }
            if let n = project.next, project.status != "done" {
                Text("Дальше: " + n.title + (n.due.map { ", " + Words.dayLabel($0, today: today) } ?? ""))
                    .font(Typo.meta).foregroundStyle(Palette.ink)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .opacity(project.status == "done" ? 0.7 : 1)
    }

    private var late: Bool {
        guard project.status != "done", let end = project.course ? project.endsOn : project.deadline else { return false }
        return end < today
    }
}

/// A project or a course open: status, description, steps, course notes.
struct ProjectCard: View {
    @Environment(Shell.self) private var shell
    let project: ProjectItem
    @State private var status = 0
    @State private var step = ""
    @FocusState private var typing: Bool

    private var model: ProjectsModel { shell.projects }
    private var statuses: [String] { project.course ? ProjectsModel.courseStatuses : ProjectsModel.projectStatuses }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name).font(Typo.title).foregroundStyle(Palette.ink)
                    let note = ProjectsModel.note(project, today: model.date)
                    if !note.isEmpty { Text(note).font(Typo.meta).foregroundStyle(Palette.ink2) }
                }
                Pills(items: statuses.map(ProjectsModel.statusTitle), selected: $status)
                    .onChange(of: status) { _, i in withAnimation(.snappy) { model.setStatus(project, statuses[i]) } }

                if let d = project.description, !d.isEmpty {
                    Text(d).font(Typo.callout).foregroundStyle(Palette.ink2)
                }
                if let p = project.progress { Progress(value: Double(p) / 100, tint: Palette.ink) }
                links

                steps

                if project.course, let list = model.notes[project.id], !list.isEmpty {
                    BlockTitle(title: "Заметки курса")
                    Card {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, n in
                            Button { shell.noteEditor = NoteEditor(note: n) } label: { NoteRow(note: n, first: i == 0) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
        .task {
            status = statuses.firstIndex(of: project.status) ?? 0
            await model.open(project)
        }
    }

    /// The course's own page and its certificate, outside Life OS.
    @ViewBuilder private var links: some View {
        external("Страница курса", project.link)
        external("Сертификат", project.certificate)
    }

    @ViewBuilder private func external(_ title: String, _ link: String?) -> some View {
        if let link, !link.isEmpty, let url = URL(string: link) {
            SwiftUI.Link(destination: url) {
                Label(title, systemImage: "arrow.up.right.square").font(Typo.callout)
                    .foregroundStyle(Palette.ink).frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder private var steps: some View {
        let list = (model.steps[project.id] ?? []).sorted { !$0.done && $1.done }
        BlockTitle(title: "Шаги", trailing: list.isEmpty ? nil : "\(list.filter(\.done).count) из \(list.count)")
        if !list.isEmpty {
            Card {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                    TaskRow(task: t, today: model.date, first: i == 0,
                            toggle: { withAnimation(.snappy) { model.toggle(t, of: project) } }, open: {})
                }
            }
        }
        HStack(spacing: Space.s) {
            TextField(project.course ? "Следующий модуль" : "Следующий шаг", text: $step)
                .focused($typing)
                .submitLabel(.done)
                .onSubmit(addStep)
                .font(Typo.body).foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.l).frame(height: 52)
                .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            if !step.trimmingCharacters(in: .whitespaces).isEmpty { PlusButton(action: addStep) }
        }
    }

    private func addStep() {
        withAnimation(.snappy) { model.addStep(step, to: project) }
        step = ""
        typing = false
    }
}
