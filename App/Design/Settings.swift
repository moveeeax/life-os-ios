import AuthenticationServices
import SwiftUI

/// Settings over the tab, as the site's profile page has them: the account,
/// Mi Fitness, Google Calendar, GitHub, LeetCode, Ani's lines, API keys.
struct SettingsScreen: View {
    @Environment(Shell.self) private var shell
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var web
    @State private var unlinking = false
    @State private var wipe = false
    @State private var leetcode = ""
    @State private var keyName = ""
    @State private var keyScope = "full"
    @State private var password = false

    private var model: SettingsModel { shell.settings }

    var body: some View {
        Page(title: "Настройки", back: { withAnimation(.snappy) { shell.place = nil } }) {
            if model.phase == .loading {
                ForEach(0..<3, id: \.self) { _ in Placeholder(height: 96) }
            } else {
                if let problem = model.problem {
                    Text(problem).font(Typo.meta).foregroundStyle(Palette.ink2)
                        .onTapGesture { model.problem = nil }
                }
                account
                mi
                calendar
                github
                leetcodeBlock
                ani
                keys
            }
        }
        .task { await model.reload() }
        .sheet(isPresented: $password) {
            PasswordSheet()
                .presentationDetents([.medium])
                .presentationCornerRadius(Radius.sheet)
                .presentationBackground(Palette.paper)
        }
    }

    // MARK: Account

    private var account: some View {
        block("Аккаунт") {
            Row(title: model.name ?? "Без имени", subtitle: shell.today.email, first: true) { EmptyView() }
            Button { password = true } label: {
                Row(title: "Сменить пароль") { chevron }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Mi Fitness

    @ViewBuilder private var mi: some View {
        if let s = model.mi {
            block("Mi Fitness", note: s.status == "ok" ? "Браслет и весы: сон, шаги, пульс, вес." : nil) {
                switch model.miLink {
                case .waiting(let start):
                    MiWaiting(start: start, open: { if let u = URL(string: start.confirmUrl) { openURL(u) } },
                              cancel: model.cancelMiLink)
                case .starting:
                    Row(title: "Спрашиваю Xiaomi…", first: true) { ProgressView() }
                default:
                    miState(s)
                }
            }
            if case .failed(let why) = model.miLink {
                Text(why).font(Typo.meta).foregroundStyle(Palette.alert)
            }
        }
    }

    @ViewBuilder private func miState(_ s: MiStatus) -> some View {
        switch s.status {
        case "ok":
            Row(title: "Аккаунт \(s.account ?? "–")", subtitle: "подключен " + SettingsModel.when(s.linkedAt), first: true) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.body)
            }
            Row(title: "Последняя синхронизация",
                subtitle: s.lastSync.map { SettingsModel.when($0.finishedAt) + " · " + SettingsModel.syncWord($0.status) }
                    ?? "еще не было") { EmptyView() }
            syncRow
            Menu {
                ForEach(SettingsModel.regions, id: \.code) { r in
                    Button(r.title) { model.setRegion(r.code) }
                }
                Divider()
                Button("Определить по данным") { model.detectRegion() }
            } label: {
                Row(title: "Регион", subtitle: SettingsModel.regionTitle(s.region)
                    + (s.regionDetected == false ? " · данных пока не нашлось" : "")) { chevron }
            }
            .buttonStyle(.plain)
            if unlinking {
                VStack(alignment: .leading, spacing: Space.s) {
                    Toggle(isOn: $wipe) {
                        Text("Удалить и все данные браслета").font(Typo.callout).foregroundStyle(Palette.ink)
                    }
                    .tint(Palette.alert)
                    HStack {
                        Button("Отключить") { model.unlinkMi(deleteData: wipe); unlinking = false }
                            .foregroundStyle(Palette.alert)
                        Spacer()
                        Button("Оставить") { unlinking = false; wipe = false }.foregroundStyle(Palette.ink)
                    }
                    .font(Typo.callout.weight(.semibold))
                    .frame(minHeight: 44)
                }
                .padding(.vertical, Space.s)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            } else {
                danger("Отключить") { withAnimation(.snappy) { unlinking = true } }
            }
        case "reauth_required":
            Row(title: "Нужно подключить заново",
                subtitle: (s.lastError == "upstream_auth" ? "Xiaomi больше не принимает сохраненный вход." : "Сохраненный вход перестал работать.")
                    + " Синхронизация стоит, собранные данные на месте.", first: true) { EmptyView() }
            Button { model.linkMi() } label: { Row(title: "Подключить заново") { chevron } }.buttonStyle(.plain)
        default:
            Row(title: "Не подключен",
                subtitle: "Вход подтверждается в приложении Xiaomi, пароль от Xiaomi сюда не вводится.", first: true) {
                EmptyView()
            }
            Button { model.linkMi() } label: { Row(title: "Подключить") { chevron } }.buttonStyle(.plain)
        }
    }

    // MARK: Calendar and GitHub

    @ViewBuilder private var calendar: some View {
        if let c = model.calendar, c.configured {
            block("Google Календарь", note: "Встречи на «Сегодня» и в ленте дня.") {
                if let link = c.link {
                    Row(title: link.email ?? "Подключен",
                        subtitle: link.broken == true ? "Google отозвал доступ, подключи заново" : "подключен", first: true) {
                        if link.broken == true { action("Заново", busy: false) { consent(model.calendarConsent) } }
                    }
                    danger("Отключить") { model.unlinkCalendar() }
                } else {
                    Button { consent(model.calendarConsent) } label: {
                        Row(title: "Подключить", subtitle: "откроется окно Google", first: true) { chevron }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var github: some View {
        if let g = model.github, g.configured {
            block("GitHub", note: "Публичные репозитории и что в них требует внимания.") {
                if g.linked {
                    Row(title: g.login ?? "Подключен",
                        subtitle: g.syncError.map { "ошибка синхронизации: " + $0 }
                            ?? ("синхронизация " + SettingsModel.when(g.syncedAt)), first: true) { EmptyView() }
                    if let org = g.orgHint {
                        Text("Организация \(org) не отдала репозитории: разреши приложение в ее настройках на GitHub.")
                            .font(Typo.meta).foregroundStyle(Palette.ink2).padding(.vertical, Space.s)
                    }
                    danger("Отключить") { model.unlinkGithub() }
                } else {
                    Button { consent(model.githubConsent) } label: {
                        Row(title: "Подключить", subtitle: "откроется окно GitHub", first: true) { chevron }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// The provider's consent in a sign-in window over the app. The site
    /// takes the answer itself and shows its page; closing the window brings
    /// the person back, and the links are read again.
    private func consent(_ where: @escaping () async -> URL?) {
        Task {
            guard let url = await `where`() else { return }
            _ = try? await web.authenticate(using: url, callbackURLScheme: "lifeos")
            await model.reload()
        }
    }

    // MARK: LeetCode

    private var leetcodeBlock: some View {
        block("LeetCode") {
            if let p = model.leetcode {
                Row(title: p.username,
                    subtitle: p.lastError.map { "ошибка: " + $0 }
                        ?? p.total.map { "решено \($0): легких \(p.easy ?? 0), средних \(p.medium ?? 0), сложных \(p.hard ?? 0)" }
                        ?? "данные придут после первой загрузки", first: true) { EmptyView() }
                danger("Убрать профиль") { model.removeLeetCode() }
            } else {
                HStack(spacing: Space.s) {
                    TextField("Имя на LeetCode", text: $leetcode)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(Typo.body).foregroundStyle(Palette.ink)
                    action("Сохранить", busy: model.busy.contains("leetcode")) { model.setLeetCode(leetcode) }
                        .disabled(leetcode.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .frame(minHeight: 52)
            }
        }
    }

    // MARK: Ani

    private var ani: some View {
        block("Реплики Ани", note: "Выключенные виды она не говорит сама.") {
            ForEach(Array(SettingsModel.lineKinds.enumerated()), id: \.element.kind) { i, k in
                Toggle(isOn: Binding(get: { !model.muted.contains(k.kind) }, set: { model.mute(k.kind, !$0) })) {
                    Text(k.title).font(Typo.body).foregroundStyle(Palette.ink)
                }
                .tint(Palette.ink)
                .frame(minHeight: 48)
                .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) } }
            }
        }
    }

    // MARK: API keys

    private var keys: some View {
        block("Ключи API", note: "Для Claude и скриптов. Ключ показывается один раз.") {
            if let key = model.newKey {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(verbatim: key).font(.system(size: 14, design: .monospaced)).foregroundStyle(Palette.ink)
                        .textSelection(.enabled)
                    HStack {
                        Button("Скопировать") { UIPasteboard.general.string = key }
                        Spacer()
                        Button("Готово") { model.newKey = nil }
                    }
                    .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                    .frame(minHeight: 44)
                }
                .padding(.vertical, Space.s)
            }
            ForEach(Array(model.keys.enumerated()), id: \.element.id) { i, k in
                Row(title: k.name, subtitle: "\(k.prefix)… · \(SettingsModel.scopeTitle(k.scope)) · "
                    + (k.lastUsedAt.map { "был " + SettingsModel.when($0) } ?? "не использовался"),
                    first: i == 0 && model.newKey == nil) {
                    Button { model.revoke(k) } label: {
                        Image(systemName: "trash").foregroundStyle(Palette.alert)
                            .frame(width: Radius.tap, height: Radius.tap)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Отозвать ключ")
                }
            }
            HStack(spacing: Space.s) {
                TextField("Название нового ключа", text: $keyName)
                    .font(Typo.body).foregroundStyle(Palette.ink)
                Menu {
                    Picker("Доступ", selection: $keyScope) {
                        Text("Полный доступ").tag("full")
                        Text("Только чтение").tag("read")
                        Text("Только MCP Ани").tag("ani")
                    }
                } label: {
                    Text(SettingsModel.scopeTitle(keyScope)).font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                action("Создать", busy: model.busy.contains("keys")) {
                    model.createKey(name: keyName, scope: keyScope)
                    keyName = ""
                }
                .disabled(keyName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .frame(minHeight: 52)
            .overlay(alignment: .top) {
                if !model.keys.isEmpty || model.newKey != nil { Rectangle().fill(Palette.hairline).frame(height: 1) }
            }
        }
    }

    // MARK: Parts

    private func block(_ title: String, note: String? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            BlockTitle(title: title)
            if let note { Text(note).font(Typo.meta).foregroundStyle(Palette.ink2) }
            Card { content() }
        }
    }

    /// A red line that does something hard to undo.
    private func danger(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(Typo.body).foregroundStyle(Palette.alert)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink3)
    }

    /// "Синхронизировать сейчас": the week asked from Xiaomi again, with
    /// the run watched until it ends.
    @ViewBuilder private var syncRow: some View {
        let running = model.busy.contains("mi") || { if case .running = model.miSync { true } else { false } }()
        Button(action: model.syncMi) {
            HStack(spacing: Space.m) {
                Group {
                    if running {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 17, weight: .semibold))
                    }
                }
                .frame(width: 24)
                .foregroundStyle(Palette.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(running ? "Идет синхронизация недели…" : "Синхронизировать сейчас")
                        .font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                    if let note = syncNote {
                        Text(note).font(Typo.meta).foregroundStyle(syncFailed ? Palette.alert : Palette.ink2)
                    }
                }
                Spacer()
            }
            .padding(.vertical, Space.m)
            .frame(minHeight: 52)
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(running)
    }

    private var syncNote: String? {
        switch model.miSync {
        case .running: "данные за последние 7 дней, обычно минута-две"
        case .finished(true): "готово, данные за неделю обновлены"
        case .finished(false): "синхронизация закончилась ошибкой"
        case .slow: "идет дольше обычного, результат появится выше"
        case nil: "данные за последние 7 дней"
        }
    }

    private var syncFailed: Bool { model.miSync == .finished(ok: false) }

    private func action(_ title: String, busy: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Group {
                if busy { ProgressView() } else { Text(title) }
            }
            .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
            .padding(.horizontal, 12).frame(minHeight: 36)
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
            .frame(minHeight: Radius.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The QR sign-in under way: on the phone itself the confirmation opens in
/// the Xiaomi app or its page; the QR is for another phone.
struct MiWaiting: View {
    let start: MiLinkStart
    let open: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Подтверди вход в Xiaomi. Экран сам поймет, когда готово.")
                .font(Typo.callout).foregroundStyle(Palette.ink)
            InkButton(title: "Открыть Xiaomi", action: open)
            if let data = Data(base64Encoded: start.qrPngBase64), let image = UIImage(data: data) {
                HStack {
                    Image(uiImage: image).interpolation(.none).resizable().frame(width: 140, height: 140)
                    Text("Или отсканируй с другого телефона в приложении Mi Fitness.")
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = max(0, Int((Day.moment(start.expiresAt) ?? ctx.date).timeIntervalSince(ctx.date)))
                HStack {
                    Text("Код действует еще \(left / 60):\(String(format: "%02d", left % 60))")
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                    Spacer()
                    Button("Отмена", action: cancel).font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                        .frame(minHeight: 44)
                }
            }
        }
        .padding(.vertical, Space.m)
    }
}

/// The current password and a new one; every other session ends.
struct PasswordSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var old = ""
    @State private var new = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Сменить пароль").font(Typo.section).foregroundStyle(Palette.ink)
            SecureField("Текущий пароль", text: $old).textContentType(.password)
                .padding(Space.l).background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field))
            SecureField("Новый, от 8 знаков", text: $new).textContentType(.newPassword)
                .padding(Space.l).background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field))
            Text("Остальные входы в аккаунт закончатся, на сайте придется войти заново.")
                .font(Typo.meta).foregroundStyle(Palette.ink2)
            if let problem { Text(problem).font(Typo.meta).foregroundStyle(Palette.alert) }
            InkButton(title: "Сменить", busy: busy) {
                busy = true
                Task {
                    problem = await shell.settings.changePassword(old: old, new: new)
                    busy = false
                    if problem == nil { dismiss() }
                }
            }
            .disabled(old.isEmpty || new.count < 8 || busy)
        }
        .font(Typo.body)
        .padding(Space.edge)
        .padding(.top, Space.m)
    }
}
