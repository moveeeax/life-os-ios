import SwiftUI

/// The talk with Ani over her: her reply in a bubble at the top (with the
/// changes she proposes, each made only on a tap), a field at the bottom, and
/// the Life OS login when there is no session.
struct ChatView: View {
    let chat: Chat
    @State private var text = ""
    @State private var hidden: String?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 12) {
            if let turn = chat.turn, hidden != turn.id + turn.status {
                bubble(turn)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { withAnimation { hidden = turn.id + turn.status } }
            }
            Spacer(minLength: 0)
            if let problem = chat.problem {
                Text(problem)
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            switch chat.state {
            case .signedOut: LoginView(chat: chat)
            case .starting: EmptyView()
            case .idle, .waiting: field
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .animation(.easeOut(duration: 0.25), value: chat.turn?.status)
    }

    // MARK: Her bubble

    private func bubble(_ turn: Turn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(turn.text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if let reply = turn.reply {
                ScrollView {
                    Text(reply)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: true)
            } else if turn.open {
                Thinking()
            }
            ForEach(turn.actions) { action in
                ActionRow(action: action, chat: chat)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: The field

    private var field: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Сказать Ани", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.leading, 16)
                .padding(.vertical, 10)
            Button(action: send) {
                Image(systemName: chat.state == .waiting ? "ellipsis.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .symbolEffect(.pulse, isActive: chat.state == .waiting)
            }
            .disabled(chat.state == .waiting || text.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.trailing, 6)
            .padding(.bottom, 4)
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func send() {
        let message = text
        text = ""
        hidden = nil
        Task { await chat.send(message) }
    }
}

/// Three dots while her agent works on the reply.
private struct Thinking: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let n = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 3 + 1
            Text(String(repeating: "●", count: n) + String(repeating: "○", count: 3 - n))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

/// A change she proposes: Confirm makes it, as on the site.
private struct ActionRow: View {
    let action: Action
    let chat: Chat

    var body: some View {
        HStack(spacing: 10) {
            Text(action.summary)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            switch action.status {
            case "pending":
                Button("Не надо") { Task { await chat.cancel(action) } }
                    .buttonStyle(.bordered)
                Button("Да") { Task { await chat.confirm(action) } }
                    .buttonStyle(.borderedProminent)
            default:
                Text(Self.word(action.status))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .controlSize(.small)
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private static func word(_ status: String) -> String {
        switch status {
        case "confirmed", "running": "делаю…"
        case "done": "готово"
        case "failed": "не вышло"
        case "cancelled": "отменено"
        case "expired": "истекло"
        default: status
        }
    }
}

/// The Life OS login: kept in the Keychain to sign in again later.
private struct LoginView: View {
    let chat: Chat
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false

    var body: some View {
        VStack(spacing: 10) {
            Text("Вход в Life OS")
                .font(.headline)
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Пароль", text: $password)
                .textContentType(.password)
                .onSubmit(login)
            Button(action: login) {
                Text(busy ? "Вхожу…" : "Войти").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy || email.isEmpty || password.isEmpty)
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func login() {
        busy = true
        Task {
            await chat.login(email: email, password: password)
            busy = false
        }
    }
}
