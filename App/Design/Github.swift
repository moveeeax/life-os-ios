import SwiftUI

/// The public code over the tab: what needs attention, every repository,
/// the archive; a repository opens with its rules to turn into tasks or mute.
struct GithubScreen: View {
    @Environment(Shell.self) private var shell
    @State private var view = 0
    @State private var query = ""
    @State private var open: GithubRepo?

    private var model: GithubModel { shell.github }

    private var shown: [GithubRepo] {
        let list: [GithubRepo] = switch view {
        case 0: model.attention
        case 1: model.repos
        default: model.archived ?? []
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter { $0.fullName.lowercased().contains(q) || ($0.topics ?? []).contains { $0.contains(q) } }
    }

    var body: some View {
        Page(title: "GitHub", note: model.status?.login,
             back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                Placeholder(height: 44); Placeholder(height: 96); Placeholder(height: 96)
            default:
                content
            }
        }
        .task { await model.reload() }
        .onChange(of: view) { _, v in if v == 2 && model.archived == nil { Task { await model.loadArchived() } } }
        .sheet(item: $open) { r in
            RepoCard(repo: (model.repos + (model.archived ?? [])).first { $0.id == r.id } ?? r)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    @ViewBuilder private var content: some View {
        if let s = model.status, !s.configured {
            EmptyBlock(text: "GitHub на сервере не настроен.")
        } else if model.status?.linked != true {
            EmptyBlock(text: "GitHub не подключен. После входа здесь будут репозитории и то, что в них требует внимания.",
                       action: "Подключить") { withAnimation(.snappy) { shell.place = .settings } }
        } else {
            Pills(items: ["Внимание \(model.attention.count)", "Все \(model.repos.count)", "Архив"], selected: $view)
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.ink3)
                TextField("Репозиторий или тема", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            .font(Typo.body).foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.l).frame(height: 48)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))

            sync

            if shown.isEmpty {
                Text(view == 0 ? "Ничего не требует внимания" : view == 2 && model.archived == nil ? "Загружаю" : "Пусто")
                    .font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            ForEach(shown) { r in
                Button { open = r } label: { RepoTile(repo: r, today: Day.string()) }.buttonStyle(.plain)
            }
        }
    }

    /// When the list was taken and "Обновить".
    private var sync: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if let at = model.status?.syncedAt {
                    Text("Синхронизация " + Words.dayLabel(String(at.prefix(10)))).font(Typo.meta)
                        .foregroundStyle(Palette.ink2)
                }
                if let e = model.status?.syncError, !e.isEmpty {
                    Text("Последняя синхронизация упала: " + e).font(Typo.meta).foregroundStyle(Palette.alert)
                }
                if let n = model.notice { Text(n).font(Typo.meta).foregroundStyle(Palette.ink) }
                if let p = model.problem { Text(p).font(Typo.meta).foregroundStyle(Palette.alert) }
            }
            Spacer()
            Button("Обновить") { Task { await model.sync() } }
                .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(model.busy.contains("sync"))
        }
    }
}

/// A repository in the list: its name, a line of facts, what needs attention.
struct RepoTile: View {
    let repo: GithubRepo
    let today: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(repo.name).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Spacer(minLength: Space.s)
                if repo.checks == "failure" {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.alert)
                        .accessibilityLabel("Проверки падают")
                }
            }
            let line = GithubModel.line(repo, today: today)
            if !line.isEmpty { Text(line).font(Typo.meta).foregroundStyle(Palette.ink2) }
            ForEach(repo.attention, id: \.rule) { item in
                HStack(spacing: 6) {
                    Circle().fill(item.rule == "checks" || item.rule == "alerts" ? Palette.alert : Palette.ink3)
                        .frame(width: 6, height: 6)
                    Text(GithubModel.ruleTitle(item.rule) + ": " + GithubModel.detail(item.rule, repo))
                        .font(Typo.meta).foregroundStyle(Palette.ink)
                    if repo.tasks?[item.rule] != nil {
                        Image(systemName: "checklist").font(.system(size: 11)).foregroundStyle(Palette.ink2)
                    }
                }
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// A repository open: description and topics, each rule that fires with "В
/// задачи" and "Не про это", the muted ones to bring back, GitHub itself.
struct RepoCard: View {
    @Environment(Shell.self) private var shell
    let repo: GithubRepo

    private var model: GithubModel { shell.github }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(repo.fullName).font(Typo.section).foregroundStyle(Palette.ink)
                    if let d = repo.description, !d.isEmpty {
                        Text(d).font(Typo.callout).foregroundStyle(Palette.ink2)
                    }
                    Text(GithubModel.line(repo, today: Day.string())).font(Typo.meta).foregroundStyle(Palette.ink2)
                    if let t = repo.topics, !t.isEmpty {
                        Text(t.joined(separator: " · ")).font(Typo.meta).foregroundStyle(Palette.ink3)
                    }
                }

                if let p = model.problem { Text(p).font(Typo.meta).foregroundStyle(Palette.alert) }

                if !repo.attention.isEmpty {
                    BlockTitle(title: "Требует внимания")
                    Card {
                        ForEach(Array(repo.attention.enumerated()), id: \.element.rule) { i, item in
                            VStack(alignment: .leading, spacing: Space.s) {
                                Row(title: GithubModel.ruleTitle(item.rule),
                                    subtitle: GithubModel.detail(item.rule, repo), first: i == 0) { EmptyView() }
                                HStack(spacing: Space.s) {
                                    if repo.tasks?[item.rule] != nil {
                                        Text("Задача есть").font(Typo.meta).foregroundStyle(Palette.ink2)
                                    } else {
                                        action("В задачи") { await model.task(repo, item.rule) }
                                    }
                                    action("Не про это") { await model.mute(repo, item.rule, on: true) }
                                }
                                .disabled(model.busy.contains(repo.id + item.rule))
                                .padding(.bottom, Space.s)
                            }
                        }
                    }
                } else if !repo.archived {
                    Text("Ничего не требует внимания").font(Typo.meta).foregroundStyle(Palette.ink2)
                }

                if !repo.muted.isEmpty {
                    BlockTitle(title: "Заглушено")
                    Card {
                        ForEach(Array(repo.muted.enumerated()), id: \.element) { i, rule in
                            Row(title: GithubModel.ruleTitle(rule), first: i == 0) {
                                Button("Вернуть") { Task { await model.mute(repo, rule, on: false) } }
                                    .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                        }
                    }
                }

                if let url = URL(string: "https://github.com/" + repo.fullName) {
                    SwiftUI.Link(destination: url) {
                        Label("Открыть на GitHub", systemImage: "arrow.up.right.square").font(Typo.callout)
                            .foregroundStyle(Palette.ink).frame(minHeight: 44)
                    }
                }
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
    }

    private func action(_ title: String, _ work: @escaping () async -> Void) -> some View {
        Button(title) { Task { await work() } }
            .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
            .padding(.horizontal, 14).frame(height: 36)
            .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
            .frame(minHeight: 44)
    }
}
