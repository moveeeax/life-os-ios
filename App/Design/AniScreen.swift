import SwiftUI

/// Ani on the whole screen: she stands in the middle, her state on top, her
/// reply in honey under her, the records she proposes each confirmed with a
/// tap, and the field to talk at the bottom. Pulled down, she hides.
struct AniScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var confirmed: Set<Int> = []
    private let live = !UserDefaults.standard.bool(forKey: "still")

    var body: some View {
        ZStack {
            if live {
                AniView(talks: false)
            } else {
                Palette.fog.ignoresSafeArea()
                AniAvatar(size: 180, mood: .bright).frame(maxHeight: .infinity, alignment: .center).offset(y: -60)
            }

            VStack(spacing: Space.m) {
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(Palette.honey).frame(width: 8, height: 8)
                        Text("Бодрая · спал 7 ч 12").font(Typo.meta.weight(.semibold))
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 12).frame(height: 34)
                    .background(.regularMaterial, in: Capsule())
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

                reply
                field
            }
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.s)
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { if $0.translation.height > 120 { dismiss() } })
    }

    private var reply: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Обед был в 13:15, белка пока 58 из 120. Перед ногами лучше перекусить: творог и банан по плану. Записать заранее и поставить напоминание?")
                .font(Typo.callout)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                proposal(0, Palette.food, "Перекус · творог 5%, банан", "16:30 · ≈ 320 ккал, 28 г белка")
                proposal(1, Palette.ink, "Напомнить в 16:20", "задача на сегодня")
            }
            .padding(.horizontal, Space.m)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
        }
        .padding(Space.l)
        .background(Palette.honeySoft, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(alignment: .topLeading) {
            // The tail points up at her.
            Image(systemName: "triangle.fill").font(.system(size: 14)).foregroundStyle(Palette.honeySoft)
                .offset(x: 40, y: -10)
        }
    }

    private func proposal(_ i: Int, _ tint: Color, _ title: String, _ sub: String) -> some View {
        HStack(spacing: Space.m) {
            Circle().fill(tint).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.callout).foregroundStyle(Palette.ink)
                Text(sub).font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            Spacer()
            if confirmed.contains(i) {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 36)
            } else {
                Button { withAnimation(.snappy) { _ = confirmed.insert(i) } } label: {
                    Text("Да").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.onInk)
                        .frame(width: 52, height: 36)
                        .background(Palette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) } }
    }

    private var field: some View {
        HStack(spacing: Space.s) {
            TextField("Сказать Ани", text: $text, axis: .vertical)
                .font(Typo.body)
                .lineLimit(1...4)
                .padding(.leading, Space.l)
            Button {} label: {
                Image(systemName: text.isEmpty ? "mic.fill" : "arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.onInk)
                    .frame(width: 44, height: 44)
                    .background(Palette.ink, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(5)
        .background(.regularMaterial, in: Capsule())
    }
}

/// No session: email and password, as on the site, through POST auth/login
/// (`LifeOS.login`). The login is kept in the keychain so the session comes
/// back by itself. With -demo nothing is sent; -loginfailed 1 shows a refusal.
struct SignIn: View {
    var demo = false
    var done: () -> Void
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
            done()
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
            done()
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
