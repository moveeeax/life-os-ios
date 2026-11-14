import SwiftUI

/// Something that waits for the user, on Today: one line and the section it
/// opens.
struct Waiting: Identifiable, Equatable {
    let place: Place
    let text: String
    /// Overdue, not just open: the red dot.
    var late = false
    var id: Place { place }
}

extension Shell {
    /// The groups of the "Разделы" tab, in order.
    static let groups: [(title: String, places: [Place])] = [
        ("Дела", [.tasks, .goals, .projects, .notes]),
        ("Рост", [.learning, .github, .freelance]),
        ("Жизнь", [.travel, .medical]),
    ]

    /// A section's line of state on its tile; empty when there is none.
    func note(for place: Place) -> String {
        switch place {
        case .freelance: freelance.menuNote
        case .medical: medical.menuNote
        case .projects: projects.projectsNote
        case .learning: projects.learningNote
        case .github: github.menuNote
        case .settings: ""
        // A tile holds two short lines: the inbox count stays on the tasks screen.
        case .tasks:
            (today.day.sections.first { $0.place == place }?.note ?? "")
                .components(separatedBy: ", ").prefix(2).joined(separator: ", ")
        default: today.day.sections.first { $0.place == place }?.note ?? ""
        }
    }

    /// What Today's "Ждет тебя" lists; empty hides the block.
    var waiting: [Waiting] {
        Self.waiting(late: today.day.late, repos: github.attention.count,
                     medical: MedicalModel.soon(medical.day, today: medical.date).first.map {
                         $0.title + ", " + Words.dayLabel($0.date, today: medical.date)
                     })
    }

    /// Overdue tasks first, then repositories that ask for attention, then
    /// the nearest medical date of the next two weeks.
    nonisolated static func waiting(late: Int, repos: Int, medical: String?) -> [Waiting] {
        var out: [Waiting] = []
        if late > 0 {
            out.append(Waiting(place: .tasks,
                               text: Words.plural(late, "задача просрочена", "задачи просрочены", "задач просрочено"),
                               late: true))
        }
        if repos > 0 {
            out.append(Waiting(place: .github,
                               text: Words.plural(repos, "репозиторий требует внимания",
                                                  "репозитория требуют внимания", "репозиториев требуют внимания")))
        }
        if let medical { out.append(Waiting(place: .medical, text: medical)) }
        return out
    }
}

/// The fifth tab: the sections without a tab of their own as tiles in three
/// groups, each with its line of state; settings and the account below.
struct SectionsScreen: View {
    @Environment(Shell.self) private var shell
    private let columns = [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible())]

    var body: some View {
        Page(title: "Разделы", mood: shell.mood) {
            ForEach(Shell.groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(group.title).font(Typo.meta).foregroundStyle(Palette.ink2)
                        .padding(.leading, Space.xs)
                    LazyVGrid(columns: columns, spacing: Space.m) {
                        ForEach(group.places) { place in tile(place) }
                    }
                }
            }

            Card {
                Button { open(.settings) } label: {
                    Row(title: "Настройки", subtitle: "Mi Fitness, календарь, GitHub, ключи", first: true) {
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            HStack {
                Text(verbatim: shell.today.email ?? "").font(Typo.meta).foregroundStyle(Palette.ink2)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Выйти") { shell.signOut() }
                    .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                    .frame(minHeight: Radius.tap)
            }
            .padding(.horizontal, Space.xs)
        }
    }

    private func tile(_ place: Place) -> some View {
        let note = shell.note(for: place)
        return Button { open(place) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                if !note.isEmpty {
                    Text(note).font(Typo.meta).foregroundStyle(Palette.ink2)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, Space.m)
            .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(note.isEmpty ? place.title : place.title + ". " + note)
    }

    private func open(_ place: Place) {
        withAnimation(.snappy) { shell.workout = false; shell.place = place }
    }
}
