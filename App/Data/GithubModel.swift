import Foundation
import Observation

// MARK: Wire (life-os-cpp src/api/GithubController.cpp, repositories/github/RepoRepository.hpp)

/// A repository as the last sync saw it, with what needs attention.
struct GithubRepo: Decodable, Sendable, Identifiable, Equatable {
    /// One rule that fires: its id, the server's English line and, on a
    /// newer server, what fired as a code with its numbers.
    struct Item: Decodable, Sendable, Equatable {
        /// checks, alerts, prs, issues, hygiene or stale.
        let rule: String
        let detail: String
        /// failing_checks, open_alerts, open_prs, open_issues, missing_basics,
        /// never_pushed or no_recent_push; absent before the field existed.
        var code: String? = nil
        var branch: String? = nil
        var count: Int? = nil
        /// description, license, readme.
        var missing: [String]? = nil
        var months: Int? = nil
    }

    let fullName: String
    let owner: String
    let name: String
    /// public or private.
    let visibility: String
    let fork: Bool
    let archived: Bool
    let description: String?
    let topics: [String]?
    let license: String?
    let stars: Int
    let pushedAt: String?
    let defaultBranch: String?
    let openIssues: Int
    let openPrs: Int
    let openAlerts: Int
    /// success, failure, pending or none.
    let checks: String
    let hasReadme: Bool
    var attention: [Item]
    var muted: [String]
    /// The tasks made from a rule, rule to task id.
    var tasks: [String: String]?

    var id: String { fullName }
}

// MARK: Model

/// The public code: the repositories of the linked GitHub account, those
/// that need attention first; a rule of one becomes a task or is muted
/// ("не про это").
///
/// Sources: GET github (the link), GET github/repos {view: all | archived,
/// limit 200}. Online at once (the answers carry the new row or task): POST
/// github/sync (once a minute, 429 sync_too_soon before), PUT and DELETE
/// github/repos/{owner}/{name}/mutes/{rule}, POST
/// github/repos/{owner}/{name}/task {rule}. Linking lives in Settings.
@MainActor
@Observable
final class GithubModel {
    nonisolated static let rules = ["checks", "alerts", "prs", "issues", "hygiene", "stale"]

    private(set) var phase: Phase = .loading
    private(set) var status: GithubStatus?
    private(set) var repos: [GithubRepo] = []
    private(set) var archived: [GithubRepo]?
    private(set) var busy: Set<String> = []
    private(set) var problem: String?
    /// "Синхронизация запущена", shown under the header once.
    private(set) var notice: String?

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            status = GithubStatus(configured: true, linked: true, login: "moveeeax", syncedAt: "2026-11-09T06:00:00Z",
                                  syncError: nil, orgHint: nil)
            repos = Self.demoRepos
            phase = .shown
        }
    }

    var attention: [GithubRepo] { repos.filter { !$0.attention.isEmpty } }

    var menuNote: String {
        guard status?.linked == true else { return "" }
        let n = attention.count
        return n > 0 ? Words.plural(n, "репозиторий требует внимания", "репозитория требуют внимания",
                                    "репозиториев требуют внимания")
            : Words.plural(repos.count, "репозиторий", "репозитория", "репозиториев")
    }

    func reload(fresh: Bool = false) async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        async let s: GithubStatus? = try? await link.get("github", fresh: fresh)
        async let r: [GithubRepo]? = try? await link.get("github/repos", ["view": "all", "limit": "200"], fresh: fresh)
        let (st, list) = await (s, r)
        guard ticket == self.ticket else { return }
        if st == nil && list == nil && phase == .loading && link.offline { return }
        status = st ?? status
        repos = list ?? repos
        phase = .shown
    }

    func loadArchived() async {
        guard !demo else { archived = []; return }
        archived = try? await link.get("github/repos", ["view": "archived", "limit": "200"])
    }

    /// "Sync now": the server queues it; the list reloads a little later.
    func sync() async {
        guard !demo else { notice = "Синхронизация запущена"; return }
        await run("sync") {
            _ = try await LifeOS.shared.call("POST", "github/sync")
            self.notice = "Синхронизация запущена, список обновится через минуту"
        }
        guard problem == nil else { return }
        try? await Task.sleep(for: .seconds(20))
        await reload(fresh: true)
    }

    func mute(_ repo: GithubRepo, _ rule: String, on: Bool) async {
        if demo {
            if let i = repos.firstIndex(of: repo) {
                if on { repos[i].muted.append(rule); repos[i].attention.removeAll { $0.rule == rule } }
                else { repos[i].muted.removeAll { $0 == rule } }
            }
            return
        }
        await run(repo.id + rule) {
            let row: GithubRepo = try await self.ask(on ? "PUT" : "DELETE", "github/repos/\(repo.fullName)/mutes/\(rule)")
            self.replace(row)
        }
    }

    func task(_ repo: GithubRepo, _ rule: String) async {
        if demo {
            if let i = repos.firstIndex(of: repo) { repos[i].tasks = (repos[i].tasks ?? [:]).merging([rule: "t"]) { $1 } }
            return
        }
        struct Made: Decodable { let taskId: String }
        await run(repo.id + rule) {
            let made: Made = try await self.ask("POST", "github/repos/\(repo.fullName)/task", ["rule": rule])
            if let i = self.repos.firstIndex(where: { $0.id == repo.id }) {
                self.repos[i].tasks = (self.repos[i].tasks ?? [:]).merging([rule: made.taskId]) { $1 }
            }
        }
    }

    private func replace(_ row: GithubRepo) {
        if let i = repos.firstIndex(where: { $0.id == row.id }) { repos[i] = row }
        if let i = archived?.firstIndex(where: { $0.id == row.id }) { archived?[i] = row }
    }

    private func run(_ what: String, _ work: () async throws -> Void) async {
        busy.insert(what)
        problem = nil
        defer { busy.remove(what) }
        do { try await work() } catch { problem = Self.say(error) }
    }

    private func ask<T: Decodable>(_ method: String, _ path: String, _ json: [String: Any]? = nil) async throws -> T {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        return try Wire.decode(T.self, from: try await LifeOS.shared.call(method, path, body: body))
    }

    nonisolated static func say(_ error: Error) -> String {
        if case let LifeOS.Failure.api(_, code, _) = error {
            switch code {
            case "sync_too_soon": return "Синхронизация уже была меньше минуты назад."
            case "github_not_linked": return "GitHub не подключен."
            default: break
            }
        }
        return SettingsModel.say(error)
    }

    // MARK: Words

    nonisolated static func ruleTitle(_ rule: String) -> String {
        switch rule {
        case "checks": "Проверки"
        case "alerts": "Dependabot"
        case "prs": "Pull requests"
        case "issues": "Issues"
        case "hygiene": "Гигиена"
        case "stale": "Заброшен"
        default: rule
        }
    }

    /// The rule's line in Russian: from the item's code and numbers when the
    /// server sends them, else from the repository's own counts.
    nonisolated static func detail(_ item: GithubRepo.Item, _ r: GithubRepo) -> String {
        switch item.code {
        case "failing_checks": return "падают на " + (item.branch ?? r.defaultBranch ?? "основной ветке")
        case "open_alerts" where item.count != nil:
            return Words.plural(item.count!, "открытый алерт", "открытых алерта", "открытых алертов")
        case "open_prs" where item.count != nil:
            return Words.plural(item.count!, "открытый PR", "открытых PR", "открытых PR")
        case "open_issues" where item.count != nil:
            return Words.plural(item.count!, "открытый issue", "открытых issue", "открытых issues")
        case "missing_basics" where item.missing != nil:
            let words = item.missing!.map { m in
                switch m { case "description": "описания"; case "license": "лицензии"; case "readme": "README"; default: m }
            }
            return words.isEmpty ? "все на месте" : "нет " + words.joined(separator: ", ")
        case "never_pushed": return "ни одного пуша: в архив?"
        case "no_recent_push" where item.months != nil:
            return Words.plural(item.months!, "месяц", "месяца", "месяцев") + " без пушей: в архив?"
        default: return detail(item.rule, r)
        }
    }

    /// The rule's line in Russian, from the repository's own counts.
    nonisolated static func detail(_ rule: String, _ r: GithubRepo) -> String {
        switch rule {
        case "checks": return "падают на " + (r.defaultBranch ?? "основной ветке")
        case "alerts": return Words.plural(r.openAlerts, "открытый алерт", "открытых алерта", "открытых алертов")
        case "prs": return Words.plural(r.openPrs, "открытый PR", "открытых PR", "открытых PR")
        case "issues": return Words.plural(r.openIssues, "открытый issue", "открытых issue", "открытых issues")
        case "hygiene":
            var missing: [String] = []
            if (r.description ?? "").isEmpty { missing.append("описания") }
            if (r.license ?? "").isEmpty { missing.append("лицензии") }
            if !r.hasReadme { missing.append("README") }
            return missing.isEmpty ? "все на месте" : "нет " + missing.joined(separator: ", ")
        case "stale": return "больше года без пушей: в архив?"
        default: return rule
        }
    }

    /// "★ 12 · MIT · пуш 3 нояб.".
    nonisolated static func line(_ r: GithubRepo, today: String) -> String {
        var parts: [String] = []
        if r.visibility == "private" { parts.append("приватный") }
        if r.fork { parts.append("форк") }
        if r.stars > 0 { parts.append("★ \(r.stars)") }
        if let l = r.license, !l.isEmpty { parts.append(l) }
        if let p = r.pushedAt { parts.append("пуш " + Words.dayLabel(String(p.prefix(10)), today: today)) }
        return parts.joined(separator: " · ")
    }
}

extension GithubModel {
    nonisolated static let demoRepos: [GithubRepo] = [
        GithubRepo(fullName: "moveeeax/terraform-aws-eks", owner: "moveeeax", name: "terraform-aws-eks",
                   visibility: "public", fork: false, archived: false, description: "EKS cluster module",
                   topics: ["terraform", "aws"], license: "MIT", stars: 14, pushedAt: "2026-11-03T10:00:00Z",
                   defaultBranch: "main", openIssues: 2, openPrs: 1, openAlerts: 0, checks: "failure",
                   hasReadme: true,
                   attention: [.init(rule: "checks", detail: "checks fail on main"),
                               .init(rule: "prs", detail: "1 open pull request"),
                               .init(rule: "issues", detail: "2 open issues")],
                   muted: [], tasks: nil),
        GithubRepo(fullName: "moveeeax/k8s-pdb-guard", owner: "moveeeax", name: "k8s-pdb-guard",
                   visibility: "public", fork: false, archived: false, description: nil, topics: [],
                   license: nil, stars: 3, pushedAt: "2026-10-20T10:00:00Z", defaultBranch: "main", openIssues: 0,
                   openPrs: 0, openAlerts: 2, checks: "success", hasReadme: true,
                   attention: [.init(rule: "alerts", detail: "2 open Dependabot alerts"),
                               .init(rule: "hygiene", detail: "no description, no license")],
                   muted: [], tasks: ["alerts": "t1"]),
        GithubRepo(fullName: "moveeeax/certcheck", owner: "moveeeax", name: "certcheck", visibility: "public",
                   fork: false, archived: false, description: "TLS expiry checker", topics: ["tls"],
                   license: "Apache-2.0", stars: 31, pushedAt: "2026-11-08T10:00:00Z", defaultBranch: "main",
                   openIssues: 0, openPrs: 0, openAlerts: 0, checks: "success", hasReadme: true, attention: [],
                   muted: ["issues"], tasks: nil),
    ]
}
