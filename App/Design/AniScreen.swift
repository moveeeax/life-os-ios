import SwiftUI

/// Ani on the whole screen: she stands in the middle, her state on top, her
/// reply in honey under her, the changes she proposes each confirmed with a
/// tap, and the field to talk at the bottom. Pulled down, she hides.
///
/// The talk is the real one (`Chat`): what is sent goes to her agent, her
/// reply and proposals come back in the card, and she says the reply in her
/// voice. With -demo 1 nothing is sent: the card is the design's.
struct AniScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Shell.self) private var shell
    @State private var dictation = Dictation()
    @State private var text = ""
    /// The field was sent since the microphone last started: the words the
    /// recognizer still delivers do not refill it.
    @State private var sentSinceMic = false
    /// The design's proposals confirmed on the example day.
    @State private var confirmed: Set<Int> = []
    /// The turn whose card went away once every proposal in it was answered.
    @State private var hiddenTurn: String?
    /// Why the microphone did not start.
    @State private var micProblem: String?
    /// The level's sheet (-levelsheet 1 opens it).
    @State private var levelOpen = UserDefaults.standard.bool(forKey: "levelsheet")
    private let live = !UserDefaults.standard.bool(forKey: "still")

    private var chat: Chat { shell.chat }

    var body: some View {
        ZStack {
            if live {
                AniView(chat: chat)
            } else {
                Palette.fog.ignoresSafeArea()
                AniAvatar(size: 180, mood: shell.mood).frame(maxHeight: .infinity, alignment: .center).offset(y: -60)
            }

            VStack(spacing: Space.m) {
                HStack(alignment: .top) {
                    if let wire = shell.aniLevel.wire {
                        AniLevelPill(wire: wire) { levelOpen = true }
                    } else {
                        // A server without GET ani/level: her state alone.
                        HStack(spacing: 6) {
                            Circle().fill(Palette.honey).frame(width: 8, height: 8)
                            Text(Words.aniState(shell.today.day.sleepMinutes)).font(Typo.meta.weight(.semibold))
                        }
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(.regularMaterial, in: Capsule())
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: Radius.tap, height: Radius.tap)
                            .background(.regularMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Спрятать Ани")
                }

                Spacer()

                if showsCard {
                    reply.transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if let problem {
                    Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }
                field
            }
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.s)
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { if $0.translation.height > 120 { dismiss() } })
        .task { if !shell.demo { await chat.start() } }
        .task { await shell.aniLevel.reload() }
        .sheet(isPresented: $levelOpen) {
            AniLevelSheet()
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
        }
        .onAppear { chat.inFront = true }
        .onDisappear {
            dictation.stop()
            // The turn goes on being read; only her voice stops with her.
            chat.inFront = false
            chat.voice.stop()
        }
        .onChange(of: dictation.text) { _, heard in
            if let fill = AniTalk.fill(heard: heard, sent: sentSinceMic) { text = fill }
        }
        .animation(.snappy, value: chat.turn?.status)
        .animation(.snappy, value: chat.state)
        // Every proposal answered and done: the checks stay a moment, then
        // the card goes and she stands alone until the next turn.
        .task(id: settledKey) {
            guard let id = cardId, AniTalk.settled(statuses) else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { hiddenTurn = id }
        }
    }

    /// The card's turn: the design's on the example day, else the last turn.
    private var cardId: String? { shell.demo ? "demo" : chat.turn?.id }

    /// Where the card's proposals stand.
    private var statuses: [String] {
        if shell.demo { return [0, 1].map { confirmed.contains($0) ? "done" : "pending" } }
        return chat.turn?.actions.map(\.status) ?? []
    }

    private var settledKey: String { (cardId ?? "") + statuses.joined(separator: ",") }

    private var showsCard: Bool {
        chat.state == .waiting || cardId == nil || hiddenTurn != cardId
    }

    private var problem: String? {
        AniTalk.problem(signedOut: chat.state == .signedOut, chat.problem) ?? micProblem
    }

    // MARK: Her card

    private var reply: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if chat.state == .waiting {
                Thinking()
            } else {
                Text(shell.demo ? AniTalk.designReply
                     : AniTalk.line(reply: chat.turn?.reply, cue: shell.cue(for: shell.tab)?.text))
                    .font(Typo.callout)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            proposals
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(Palette.honeySoft, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(alignment: .topLeading) {
            // The tail points up at her.
            Image(systemName: "triangle.fill").font(.system(size: 14)).foregroundStyle(Palette.honeySoft)
                .offset(x: 40, y: -10)
        }
    }

    /// Under her words: the design's two on the example day, what her agent
    /// proposes in the turn, or before any turn the action of her cue here.
    @ViewBuilder private var proposals: some View {
        if shell.demo {
            rows {
                proposal(0, Palette.food, "Перекус · творог 5%, банан", "16:30 · ≈ 320 ккал, 28 г белка") {
                    demoConfirm(0)
                }
                proposal(1, Palette.ink, "Напомнить в 16:20", "задача на сегодня") { demoConfirm(1) }
            }
        } else if let turn = chat.turn {
            if !turn.actions.isEmpty {
                rows {
                    ForEach(Array(turn.actions.enumerated()), id: \.element.id) { i, action in
                        let pending = action.status == "pending"
                        proposal(i, Palette.ink, action.summary, AniTalk.kindWord(action.kind),
                                 word: pending ? nil : AniTalk.word(action.status),
                                 cancel: { Task { await chat.cancel(action) } }) {
                            Task { await chat.confirm(action) }
                        }
                    }
                }
            }
        } else if let cue = shell.cue(for: shell.tab), let action = cue.action, let kind = cue.kind {
            rows {
                proposal(0, kind.tint, action, kind.title, button: action) { openSheet(kind) }
            }
        }
    }

    private func rows(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, Space.m)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
    }

    /// One proposal: a dot, what it is, and "Да" (or the cue's action) until
    /// answered; then a check, or the word of where it stands.
    private func proposal(_ i: Int, _ tint: Color, _ title: String, _ sub: String?,
                          button: String = "Да", word: String? = nil,
                          cancel: (() -> Void)? = nil,
                          action: @escaping () -> Void) -> some View {
        HStack(spacing: Space.m) {
            Circle().fill(tint).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.callout).foregroundStyle(Palette.ink)
                if let sub { Text(sub).font(Typo.meta).foregroundStyle(Palette.ink2) }
            }
            Spacer()
            if let word {
                Text(word).font(Typo.meta).foregroundStyle(Palette.ink2)
                    .frame(minWidth: 44, minHeight: 36)
            } else if confirmed.contains(i) && shell.demo {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 36)
            } else {
                if let cancel {
                    Button(action: cancel) {
                        Text("Не надо").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(Palette.fog, in: Capsule())
                            .hitArea()
                    }
                    .buttonStyle(.plain)
                }
                Button(action: action) {
                    Text(button).font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.onInk)
                        .padding(.horizontal, 14)
                        .frame(minWidth: 52, minHeight: 36)
                        .background(Palette.ink, in: Capsule())
                        .hitArea()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) } }
    }

    private func demoConfirm(_ i: Int) {
        withAnimation(.snappy) { _ = confirmed.insert(i) }
    }

    /// The cue's action is a record in the input sheet, which opens under
    /// her screen: it is left on Shell and opened once she is down.
    private func openSheet(_ kind: Kind) {
        shell.afterAni = kind
        dismiss()
    }

    // MARK: The field

    private var field: some View {
        HStack(spacing: Space.s) {
            TextField("Сказать Ани", text: $text, axis: .vertical)
                .font(Typo.body)
                .lineLimit(1...4)
                .submitLabel(.send)
                .onSubmit(send)
                .onChange(of: text) { _, typed in
                    let r = ReturnKey.read(typed)
                    guard r.text != typed || r.send else { return }
                    text = r.text
                    if r.send { send() }
                }
                .padding(.leading, Space.l)
            Button { text.isEmpty ? mic() : send() } label: {
                Image(systemName: text.isEmpty ? (dictation.listening ? "waveform" : "mic.fill") : "arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: dictation.listening)
                    .foregroundStyle(Palette.onInk)
                    .frame(width: 44, height: 44)
                    .background(Palette.ink, in: Circle())
                    .opacity(held ? 0.35 : 1)
            }
            .buttonStyle(.plain)
            .disabled(held)
            .accessibilityLabel(text.isEmpty ? (dictation.listening ? "Хватит слушать" : "Сказать голосом")
                                             : "Отправить")
        }
        .padding(5)
        .background(.regularMaterial, in: Capsule())
    }

    /// A message is typed (not being dictated) but she cannot take it yet:
    /// the arrow is dimmed.
    private var held: Bool { !text.isEmpty && !dictation.listening && !shell.demo && !AniTalk.canSend(chat.state) }

    /// Sends the field to her; kept while she still answers the last one.
    private func send() {
        if dictation.listening {
            // The last words come after the microphone stops: wait for them.
            Task {
                let heard = await dictation.finish()
                if !heard.isEmpty { text = heard }
                send()
            }
            return
        }
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !shell.demo, AniTalk.canSend(chat.state) else { return }
        text = ""
        sentSinceMic = true
        micProblem = nil
        Task { await chat.send(message) }
    }

    /// The microphone: listens until tapped again; what it hears goes into
    /// the field, and it is sent when it stops.
    private func mic() {
        if dictation.listening {
            send()
            return
        }
        micProblem = nil
        sentSinceMic = false
        hideKeyboard()
        Task {
            do { try await dictation.start() } catch {
                withAnimation(.snappy) { micProblem = AniTalk.micRefusal(error) }
            }
        }
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// The words of Ani's card, without the view: what she says, why something
/// did not go, and where a proposal stands.
enum AniTalk {
    /// Her reply on the example day, as the design draws it.
    static let designReply = "Обед был в 13:15, белка пока 58 из 120. Перед ногами лучше перекусить: "
        + "творог и банан по плану. Записать заранее и поставить напоминание?"

    /// Her reply to the last turn; before one (or when it has no words), her
    /// cue in the section in front; else a greeting.
    nonisolated static func line(reply: String?, cue: String?) -> String {
        if let reply, !reply.isEmpty { return reply }
        if let cue, !cue.isEmpty { return cue }
        return "Привет. Что записать?"
    }

    /// The arrow sends only while she is free: not while the session is
    /// checked or her last answer is still coming.
    nonisolated static func canSend(_ state: Chat.State) -> Bool { state == .idle }

    /// Every proposal of a turn answered and through: done, or declined. A
    /// failed one keeps the card so its word stays in sight.
    nonisolated static func settled(_ statuses: [String]) -> Bool {
        !statuses.isEmpty && statuses.allSatisfy { $0 == "done" || $0 == "cancelled" }
    }

    /// What the recognizer's words put in the field: nothing once the field
    /// was sent since the microphone started (its last words arrive after
    /// the stop), nor for an empty hearing.
    nonisolated static func fill(heard: String, sent: Bool) -> String? {
        sent || heard.isEmpty ? nil : heard
    }

    /// The line under the card: the chat's own, or the session gone.
    nonisolated static func problem(signedOut: Bool, _ problem: String?) -> String? {
        problem ?? (signedOut ? "Сессия закончилась, войди снова." : nil)
    }

    /// Where a proposal stands once answered (the site's chat.ts).
    nonisolated static func word(_ status: String) -> String {
        switch status {
        case "confirmed", "running": "делаю…"
        case "done": "готово"
        case "failed": "не вышло"
        case "cancelled": "отменено"
        case "expired": "истекло"
        default: status
        }
    }

    /// What a proposal touches, by its kind (openapi AniAction.kind).
    nonisolated static func kindWord(_ kind: String) -> String? {
        switch kind {
        case "create_task", "complete_task": "задача"
        case "check_habit": "привычка"
        case "add_note", "journal_note": "заметка"
        case "tg_send", "tg_edit": "Telegram"
        case "calendar_add", "calendar_move", "calendar_remove": "календарь"
        case "add_food": "еда"
        case "add_spend": "траты"
        default: nil
        }
    }

    /// Why the microphone did not start.
    nonisolated static func micRefusal(_ error: Error) -> String {
        if case Dictation.Failure.denied = error {
            return "Нет доступа к микрофону. Разреши его в Настройках или напиши текстом."
        }
        return "Голос сейчас недоступен. Напиши текстом."
    }
}

/// Three dots while her agent works on the reply.
private struct Thinking: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let n = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 3 + 1
            Text(String(repeating: "●", count: n) + String(repeating: "○", count: 3 - n))
                .font(Typo.meta)
                .foregroundStyle(Palette.ink2)
        }
        .accessibilityLabel("Ани думает")
    }
}

/// No session: email and password, as on the site, through POST auth/login
/// (`LifeOS.login`). The login is kept in the keychain so the session comes
/// back by itself. With -demo nothing is sent; -loginfailed 1 shows a refusal.
struct SignIn: View {
    var demo = false
    /// Signed in, with the email given (nil on the example day).
    var done: (String?) -> Void
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    /// Why the last try did not sign in; nil before one.
    @State private var problem: String? =
        UserDefaults.standard.bool(forKey: "loginfailed") ? SignIn.wrong : nil

    private static let wrong = "Неверный email или пароль"
    /// The pair was refused: the password field is outlined.
    private var failed: Bool { problem == Self.wrong }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Spacer()
            AniAvatar(size: 72, mood: .bright, ring: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Life OS").font(.system(size: 34, weight: .semibold)).foregroundStyle(Palette.ink)
                Text(verbatim: "Тот же email и пароль, что на сайте\nlife-os.tarassov.me").font(Typo.callout)
                    .foregroundStyle(Palette.ink2)
            }
            VStack(spacing: Space.s) {
                TextField("Email", text: $email)
                    .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    .padding(.horizontal, Space.l).frame(height: 54)
                    .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                SecureField("Пароль", text: $password)
                    .textContentType(.password)
                    .padding(.horizontal, Space.l).frame(height: 54)
                    .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .strokeBorder(failed ? Palette.alert : .clear, lineWidth: 1.5))
            }
            if let problem {
                Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)
            }
            InkButton(title: "Войти", busy: busy) { Task { await signIn() } }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, Space.edge)
        .background(Palette.fog.ignoresSafeArea())
    }

    private func signIn() async {
        guard !busy else { return }
        if demo {
            busy = true
            try? await Task.sleep(for: .seconds(0.8))
            busy = false
            done(nil)
            return
        }
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty, !password.isEmpty else {
            withAnimation(.snappy) { problem = "Нужны email и пароль" }
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await LifeOS.shared.login(email: email, password: password)
            problem = nil
            done(email)
        } catch {
            withAnimation(.snappy) { problem = Self.refusal(error) }
        }
    }

    /// Why POST auth/login did not sign in: 401 is a wrong pair (LifeOS
    /// answers it as signedOut), 429 too many tries.
    private static func refusal(_ error: Error) -> String {
        switch error {
        case LifeOS.Failure.signedOut: return wrong
        case let LifeOS.Failure.api(status, _, _):
            if status == 429 { return "Слишком много попыток. Подожди минуту" }
            if status == 400 || status == 401 || status == 403 { return wrong }
            return "Сайт не ответил. Попробуй еще раз"
        default: return "Нет сети. Попробуй еще раз"
        }
    }
}
