import Foundation
import Observation

// MARK: Wire (schemas MiAccountStatus, MiLinkStart, MiLinkStep, CalendarStatus,
// GithubStatus, LeetCodeProfile, AniPrefs, ApiKey)

struct MiStatus: Decodable, Sendable, Equatable {
    struct Sync: Decodable, Sendable, Equatable {
        let id: Int
        let status: String
        let finishedAt: String
    }
    /// none, ok or reauth_required.
    let status: String
    var account: String?
    var region: String?
    var regionDetected: Bool?
    var linkedAt: String?
    var lastOkAt: String?
    var lastError: String?
    var lastSync: Sync?
}

struct MiLinkStart: Decodable, Sendable, Equatable {
    let linkId: String
    let qrPngBase64: String
    let confirmUrl: String
    let expiresAt: String
}

struct MiLinkStep: Decodable, Sendable {
    /// pending, linked or failed.
    let state: String
    let error: String?
}

struct CalendarStatus: Decodable, Sendable, Equatable {
    struct Link: Decodable, Sendable, Equatable {
        var email: String?
        var broken: Bool?
    }
    let configured: Bool
    let link: Link?
}

struct GithubStatus: Decodable, Sendable, Equatable {
    let configured: Bool
    let linked: Bool
    let login: String?
    let syncedAt: String?
    let syncError: String?
    let orgHint: String?
}

struct LeetCodeProfile: Decodable, Sendable, Equatable {
    let username: String
    var syncedAt: String?
    var lastError: String?
    var total: Int?
    var easy: Int?
    var medium: Int?
    var hard: Int?
}

struct AniPrefs: Decodable, Sendable, Equatable {
    var muted: [String]?
}

struct ApiKey: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let prefix: String
    /// full, read or ani.
    let scope: String
    let lastUsedAt: String?
    let revokedAt: String?
    let createdAt: String
}

/// POST account/api-keys answers the key itself, not wrapped in {data}.
private struct ApiKeyCreated: Decodable {
    let key: String
}

// MARK: Model

/// The settings the site keeps on its profile page: the account, the Mi
/// Fitness link, Google Calendar, GitHub, LeetCode, Ani's muted lines and
/// the API keys. Every change needs the network: these answers decide what
/// the screen shows next, so nothing goes through the outbox.
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET auth/me, GET/PATCH/DELETE
/// fitness/account, POST fitness/account/link, GET
/// fitness/account/link/{id}, POST fitness/account/detect-region, POST
/// fitness/sync, GET/DELETE calendar, POST calendar/connect, GET/DELETE
/// github, GET github/oauth/start (its redirect), GET/PUT/DELETE
/// leetcode/profile, GET/PUT ani/prefs, GET/POST account/api-keys, DELETE
/// account/api-keys/{id}, POST account/change-password.
@MainActor
@Observable
final class SettingsModel {
    /// Where linking the Mi account by QR stands.
    enum MiLink: Equatable {
        case idle, starting
        case waiting(MiLinkStart)
        case failed(String)
    }

    private(set) var phase: Phase = .loading
    private(set) var name: String?
    /// nil: the fitness module is off or the user may not sync.
    private(set) var mi: MiStatus?
    /// A sync asked for here: under way (its run id), or how it ended.
    private(set) var miSync: MiSync?

    enum MiSync: Equatable {
        case running(run: Int)
        case finished(ok: Bool)
        /// Still not finished after the wait; the server goes on with it.
        case slow
    }
    private(set) var miLink: MiLink = .idle
    private(set) var calendar: CalendarStatus?
    private(set) var github: GithubStatus?
    private(set) var leetcode: LeetCodeProfile?
    private(set) var muted: Set<String> = []
    private(set) var keys: [ApiKey] = []
    /// A key just made: its secret, shown once.
    var newKey: String?
    /// What the last change ran into, said under the settings.
    var problem: String?
    /// A change on the way, by what it is ("mi", "calendar", ...).
    private(set) var busy: Set<String> = []

    private let demo: Bool
    private var api: LifeOS { .shared }
    private var linking: Task<Void, Never>?

    init(demo: Bool) {
        self.demo = demo
        if demo {
            name = "Михаил"
            mi = MiStatus(status: "ok", account: "17•••42", region: "de", regionDetected: true,
                          linkedAt: "2026-10-02T09:00:00Z", lastOkAt: "2026-11-09T06:10:00Z", lastError: nil,
                          lastSync: .init(id: 1, status: "done", finishedAt: "2026-11-09T06:12:00Z"))
            calendar = CalendarStatus(configured: true, link: .init(email: "michael@gmail.com", broken: false))
            github = GithubStatus(configured: true, linked: true, login: "moveeeax", syncedAt: "2026-11-09T05:00:00Z",
                                  syncError: nil, orgHint: nil)
            leetcode = LeetCodeProfile(username: "moveeeax", syncedAt: nil, lastError: nil, total: 212, easy: 98,
                                       medium: 96, hard: 18)
            muted = ["stretch"]
            keys = [ApiKey(id: "k1", name: "Claude", prefix: "cpk_7f2a", scope: "full",
                           lastUsedAt: "2026-11-09T07:00:00Z", revokedAt: nil, createdAt: "2026-09-01T00:00:00Z")]
            phase = .shown
        }
    }

    func reload() async {
        guard !demo else { return }
        async let me: Me? = try? api.me()
        async let m: MiStatus? = try? ask("GET", "fitness/account")
        async let c: CalendarStatus? = try? ask("GET", "calendar")
        async let g: GithubStatus? = try? ask("GET", "github")
        async let l: LeetCodeProfile?? = try? ask("GET", "leetcode/profile")
        async let p: AniPrefs? = try? ask("GET", "ani/prefs")
        async let k: [ApiKey]? = try? ask("GET", "account/api-keys")
        let (me1, mi1, cal1, gh1, lc1, prefs1, keys1) = await (me, m, c, g, l, p, k)
        name = me1?.user.fullName
        mi = mi1
        calendar = cal1
        github = gh1
        if let lc1 { leetcode = lc1 }
        if let prefs1 { muted = Set(prefs1.muted ?? []) }
        keys = (keys1 ?? []).filter { $0.revokedAt == nil }
        phase = .shown
    }

    // MARK: Mi Fitness

    /// Asks Xiaomi for a QR sign-in, then waits for it to be confirmed.
    func linkMi() {
        guard !demo, miLink == .idle || isFailed else { return }
        linking?.cancel()
        miLink = .starting
        linking = Task {
            do {
                let start: MiLinkStart = try await ask("POST", "fitness/account/link", json: [:])
                miLink = .waiting(start)
                let until = Day.moment(start.expiresAt) ?? .now.addingTimeInterval(180)
                while !Task.isCancelled && Date.now < until {
                    let step: MiLinkStep = try await ask("GET", "fitness/account/link/\(start.linkId)")
                    if step.state == "linked" { miLink = .idle; await reload(); return }
                    if step.state == "failed" { miLink = .failed(Self.miLinkError(step.error)); return }
                    try await Task.sleep(for: .seconds(1))
                }
                if !Task.isCancelled { miLink = .failed("Код истек, пока его не подтвердили.") }
            } catch is CancellationError {
                miLink = .idle
            } catch let LifeOS.Failure.api(status, code, _) {
                miLink = .failed(Self.miLinkError(status == 429 ? "rate_limited" : code))
            } catch {
                miLink = .failed(Self.say(error))
            }
        }
    }

    func cancelMiLink() {
        linking?.cancel()
        linking = nil
        miLink = .idle
    }

    private var isFailed: Bool { if case .failed = miLink { true } else { false } }

    func setRegion(_ region: String) {
        run("mi") { self.mi = try await self.ask("PATCH", "fitness/account", json: ["region": region]) }
    }

    func detectRegion() {
        run("mi") { self.mi = try await self.ask("POST", "fitness/account/detect-region", json: [:]) }
    }

    /// The last week asked from Xiaomi again, then watched: GET
    /// fitness/account every few seconds until its last finished run is this
    /// one (or a later one), three minutes at most.
    func syncMi() {
        if demo {
            miSync = .running(run: 0)
            Task {
                try? await Task.sleep(for: .seconds(2))
                miSync = .finished(ok: true)
            }
            return
        }
        guard !busy.contains("mi") else { return }
        if case .running = miSync { return }
        struct Queued: Decodable { let runId: Int }
        run("mi") {
            let q: Queued = try await self.ask("POST", "fitness/sync",
                                               json: ["from": Day.string(-6), "to": Day.string()])
            self.miSync = .running(run: q.runId)
            Task { await self.watchSync(q.runId) }
        }
    }

    private func watchSync(_ run: Int) async {
        for _ in 0..<45 {
            try? await Task.sleep(for: .seconds(4))
            guard miSync == .running(run: run) else { return }
            guard let s: MiStatus = try? await ask("GET", "fitness/account") else { continue }
            if let last = s.lastSync, last.id >= run {
                mi = s
                miSync = .finished(ok: Self.syncOK(last.status))
                return
            }
        }
        if miSync == .running(run: run) { miSync = .slow }
    }

    nonisolated static func syncOK(_ status: String) -> Bool { status == "succeeded" || status == "done" }

    /// "успешно", "с ошибкой" for a finished run.
    nonisolated static func syncWord(_ status: String) -> String {
        switch status {
        case "succeeded", "done": "успешно"
        case "failed": "с ошибкой"
        case "running", "queued": "идет"
        default: status
        }
    }

    func unlinkMi(deleteData: Bool) {
        run("mi") {
            _ = try await self.api.call("DELETE", "fitness/account",
                                        body: try JSONSerialization.data(withJSONObject: ["delete_data": deleteData]))
            self.mi = MiStatus(status: "none")
        }
    }

    // MARK: Calendar and GitHub

    /// Where to send the person to give Google their consent.
    func calendarConsent() async -> URL? {
        guard !demo else { return nil }
        struct Connect: Decodable { let url: String }
        do {
            let c: Connect = try await ask("POST", "calendar/connect", json: [:])
            return URL(string: c.url)
        } catch {
            problem = Self.say(error)
            return nil
        }
    }

    func unlinkCalendar() {
        run("calendar") {
            _ = try await self.api.call("DELETE", "calendar")
            self.calendar = try await self.ask("GET", "calendar")
        }
    }

    /// Where GitHub asks the person to allow the app.
    func githubConsent() async -> URL? {
        guard !demo else { return nil }
        do {
            return try await api.redirect("github/oauth/start")
        } catch {
            problem = Self.say(error)
            return nil
        }
    }

    func unlinkGithub() {
        run("github") {
            _ = try await self.api.call("DELETE", "github")
            self.github = try await self.ask("GET", "github")
        }
    }

    // MARK: LeetCode, Ani, keys, password

    func setLeetCode(_ username: String) {
        let u = username.trimmingCharacters(in: .whitespaces)
        guard !u.isEmpty else { return }
        run("leetcode") {
            self.leetcode = try await self.ask("PUT", "leetcode/profile", json: ["username": u, "tz": Day.zone])
        }
    }

    func removeLeetCode() {
        run("leetcode") {
            _ = try await self.api.call("DELETE", "leetcode/profile")
            self.leetcode = nil
        }
    }

    /// One kind of her lines muted or heard again.
    func mute(_ kind: String, _ on: Bool) {
        var next = muted
        if on { next.insert(kind) } else { next.remove(kind) }
        let before = muted
        muted = next
        guard !demo else { return }
        Task {
            do {
                let p: AniPrefs = try await ask("PUT", "ani/prefs", json: ["muted": next.sorted()])
                muted = Set(p.muted ?? [])
            } catch {
                muted = before
                problem = Self.say(error)
            }
        }
    }

    func createKey(name: String, scope: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        run("keys") {
            let body = try JSONSerialization.data(withJSONObject: ["name": name, "scope": scope])
            let made = try JSONDecoder().decode(ApiKeyCreated.self, from: try await self.api.call("POST", "account/api-keys", body: body))
            self.newKey = made.key
            let list: [ApiKey] = try await self.ask("GET", "account/api-keys")
            self.keys = list.filter { $0.revokedAt == nil }
        }
    }

    func revoke(_ key: ApiKey) {
        run("keys") {
            _ = try await self.api.call("DELETE", "account/api-keys/\(key.id)")
            self.keys.removeAll { $0.id == key.id }
        }
    }

    /// Every session ends on the server; this one gets a fresh cookie, and the
    /// saved login takes the new password.
    func changePassword(old: String, new: String) async -> String? {
        guard !demo else { return nil }
        do {
            _ = try await api.call("POST", "account/change-password",
                                   body: try JSONSerialization.data(withJSONObject: ["old_password": old, "new_password": new]))
            if let login = Keychain.load() { Keychain.save(.init(email: login.email, password: new)) }
            return nil
        } catch LifeOS.Failure.signedOut {
            return "Текущий пароль не подошел."
        } catch {
            return Self.say(error)
        }
    }

    /// A call whose answer is `{data: T}`, snake_case on the wire.
    private func ask<T: Decodable>(_ method: String, _ path: String, json: [String: Any]? = nil) async throws -> T {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        return try Wire.decode(T.self, from: try await api.call(method, path, body: body))
    }

    private func run(_ what: String, _ work: @escaping () async throws -> Void) {
        guard !demo, !busy.contains(what) else { return }
        busy.insert(what)
        problem = nil
        Task {
            do { try await work() } catch { problem = Self.say(error) }
            busy.remove(what)
        }
    }

    // MARK: Words

    nonisolated static func say(_ error: Error) -> String {
        switch error {
        case LifeOS.Failure.transport: "Нет сети. Попробуй еще раз."
        case LifeOS.Failure.signedOut: "Сессия закончилась, войди снова."
        case let LifeOS.Failure.api(status, code, message):
            switch code {
            case "sync_in_progress": "Сейчас идет синхронизация, попробуй через минуту."
            case "calendar_not_configured", "github_not_configured", "not_configured": "На сервере это не настроено."
            default: message.isEmpty ? "Сервер ответил \(status)." : message
            }
        default: "Не получилось."
        }
    }

    nonisolated static func miLinkError(_ code: String?) -> String {
        switch code {
        case "account_linked_elsewhere": "Этот аккаунт Xiaomi уже подключен у другого пользователя Life OS."
        case "different_account": "Подтвержден другой аккаунт Xiaomi. Сначала отключи текущий."
        case "xiaomi_refused": "Xiaomi не принял вход. Попробуй еще раз."
        case "xiaomi_unavailable": "Xiaomi подтвердил вход, но потом не ответил. Попробуй через минуту."
        case "rate_limited": "Слишком много попыток. Подожди десять минут."
        case "not_configured": "Подключение не настроено на сервере."
        case "upstream_unavailable": "Вход Xiaomi сейчас недоступен. Попробуй через минуту."
        default: "Подключить не получилось. Попробуй еще раз."
        }
    }

    /// Mi Fitness cloud regions, in the order the server tries them.
    nonisolated static let regions: [(code: String, title: String)] = [
        ("cn", "Китай"), ("sg", "Сингапур"), ("de", "Европа"), ("ru", "Россия"), ("us", "США"), ("i2", "Индия"),
    ]

    nonisolated static func regionTitle(_ code: String?) -> String {
        regions.first { $0.code == code }?.title ?? code ?? "–"
    }

    /// The kinds of Ani's own lines that can be muted, in words.
    nonisolated static let lineKinds: [(kind: String, title: String)] = [
        ("brief", "Утренняя сводка"), ("evening", "Вечерний итог"), ("break", "Перерыв"),
        ("stretch", "Размяться"), ("hello", "Приветствие"), ("reminder", "Напоминания"),
        ("calendar", "Календарь"), ("telegram", "Telegram"), ("webhook", "Вебхуки"),
    ]

    nonisolated static func scopeTitle(_ scope: String) -> String {
        switch scope {
        case "read": "только чтение"
        case "ani": "только MCP Ани"
        default: "полный доступ"
        }
    }

    /// "9 нояб., 11:12" for a moment of the API.
    nonisolated static func when(_ moment: String?) -> String {
        guard let d = Day.moment(moment) else { return "–" }
        let f = DateFormatter()
        f.calendar = Day.calendar
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMM, H:mm"
        return f.string(from: d)
    }
}
