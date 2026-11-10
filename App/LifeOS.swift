import Foundation

/// The Life OS API as the site's own page uses it: a session in cookies set by
/// POST /auth/login (access for 15 minutes, refresh for 7 days), rotated by
/// POST /auth/refresh, and the double-submit CSRF token (the csrf-token cookie
/// echoed in X-CSRF-Token) on every mutation. Ani's routes refuse API keys.
@MainActor
final class LifeOS {
    enum Failure: Error {
        /// No session and no saved login: the user has to sign in.
        case signedOut
        /// The server's error code and message (`{error, message}`).
        case api(status: Int, code: String, message: String)
        case transport(Error)
    }

    static let shared = LifeOS()

    /// A write the server has taken, by its path (`Link` marks old the
    /// answers it changes).
    var onWrite: (String) -> Void = { _ in }

    private let base = URL(string: "https://life-os.tarassov.me/api/v1/")!
    private let session: URLSession
    /// The one renewal under way: calls that hit 401 together wait for it.
    private let renewal = SingleFlight()

    private init() {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = .shared
        config.httpCookieAcceptPolicy = .always
        session = URLSession(configuration: config)
    }

    // MARK: Session

    /// Signs in and keeps the login for later.
    func login(email: String, password: String) async throws {
        _ = try await raw("POST", "auth/login", json: ["email": email, "password": password], retry: false)
        Keychain.save(.init(email: email, password: password))
    }

    func logout() async {
        _ = try? await raw("POST", "auth/logout", json: [:], retry: false)
        Keychain.clear()
        for cookie in HTTPCookieStorage.shared.cookies(for: base) ?? [] {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    /// The site's session cookies are here (they may still have run out).
    var hasSession: Bool {
        !(HTTPCookieStorage.shared.cookies(for: base) ?? []).isEmpty
    }

    /// True when a call can be made: the session is alive, or comes back by
    /// refresh or by the saved login.
    func ready() async -> Bool {
        (try? await raw("GET", "auth/me")) != nil
    }

    /// Like `ready`, but tells a missing session (`signedOut`) from a
    /// network that is down (`transport`).
    func check() async throws {
        _ = try await raw("GET", "auth/me")
    }

    /// The signed-in user (`{user}`, not wrapped in `{data}`).
    func me() async throws -> Me {
        try Me.decode(try await raw("GET", "auth/me").0)
    }

    // MARK: Calls

    /// A call whose JSON answer is `{data: T}`.
    func data<T: Decodable>(_ method: String, _ path: String, json: [String: Any]? = nil) async throws -> T {
        let (body, _) = try await raw(method, path, json: json)
        return try JSONDecoder().decode(Envelope<T>.self, from: body).data
    }

    /// A call with query parameters, a body already encoded and extra
    /// headers (the outbox's Idempotency-Key); the answer's bytes as they
    /// came (empty for 204).
    func call(_ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil,
              headers: [String: String] = [:]) async throws -> Data {
        try await raw(method, path, query: query, body: body, headers: headers).0
    }

    /// Where a GET that answers with a redirect sends the browser (GitHub's
    /// OAuth start): the redirect is not followed, its Location comes back.
    func redirect(_ path: String) async throws -> URL {
        for attempt in 0..<2 {
            var request = URLRequest(url: base.appending(path: path))
            request.httpMethod = "GET"
            let response: HTTPURLResponse
            do {
                response = try await session.data(for: request, delegate: NoRedirect()).1 as! HTTPURLResponse
            } catch {
                throw Failure.transport(error)
            }
            if response.statusCode == 401 && attempt == 0 { try await renew(); continue }
            if (300..<400).contains(response.statusCode),
               let to = response.value(forHTTPHeaderField: "Location"), let url = URL(string: to, relativeTo: base) {
                return url.absoluteURL
            }
            if response.statusCode == 401 { throw Failure.signedOut }
            throw Failure.api(status: response.statusCode, code: "http_\(response.statusCode)", message: "")
        }
        throw Failure.signedOut
    }

    /// A call's raw answer and its content type.
    func bytes(_ method: String, _ path: String) async throws -> (Data, String?) {
        try await raw(method, path)
    }

    /// One call; on 401 the session is refreshed (or signed in again with the
    /// saved login) and the call made once more.
    private func raw(_ method: String, _ path: String, json: [String: Any]? = nil,
                     retry: Bool = true) async throws -> (Data, String?) {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await raw(method, path, query: [:], body: body, retry: retry)
    }

    private func raw(_ method: String, _ path: String, query: [String: String], body: Data?,
                     headers: [String: String] = [:], retry: Bool = true) async throws -> (Data, String?) {
        let (data, response) = try await send(method, path, query: query, body: body, headers: headers)
        if response.statusCode == 401 && retry {
            try await renew()
            return try await raw(method, path, query: query, body: body, headers: headers, retry: false)
        }
        guard (200..<300).contains(response.statusCode) else {
            struct Body: Decodable { let error: String?; let message: String? }
            let body = try? JSONDecoder().decode(Body.self, from: data)
            if response.statusCode == 401 { throw Failure.signedOut }
            throw Failure.api(status: response.statusCode, code: body?.error ?? "http_\(response.statusCode)",
                              message: body?.message ?? "")
        }
        if method != "GET" { onWrite(path) }
        return (data, response.value(forHTTPHeaderField: "Content-Type"))
    }

    /// The session renewed once for everyone who needs it now: the server's
    /// refresh token is single-use (of two racing refreshes only one gets
    /// past, the other is 401 `revoked`) and the auth routes allow 10 calls a
    /// minute, so the screens loading together must not each renew.
    private func renew() async throws {
        try await renewal.run { try await self.renewOnce() }
    }

    private func renewOnce() async throws {
        let (_, refreshed) = try await send("POST", "auth/refresh", json: [:])
        if refreshed.statusCode >= 500 || refreshed.statusCode == 429 {
            throw Failure.api(status: refreshed.statusCode, code: "http_\(refreshed.statusCode)", message: "")
        }
        if refreshed.statusCode == 200 { return }
        guard let login = Keychain.load() else { throw Failure.signedOut }
        let (_, signed) = try await send("POST", "auth/login",
                                         json: ["email": login.email, "password": login.password])
        switch Self.renewFailure(status: signed.statusCode) {
        case nil: return
        case .signedOut: throw Failure.signedOut
        case .later:
            // Rate limited or down: the login is still good, try again later.
            throw Failure.api(status: signed.statusCode, code: "http_\(signed.statusCode)", message: "")
        }
    }

    enum RenewFailure: Equatable {
        /// The saved login was refused: the user has to sign in.
        case signedOut
        /// Too many tries or the server failing: the session may come back.
        case later
    }

    /// What signing in again with the saved login answered.
    nonisolated static func renewFailure(status: Int) -> RenewFailure? {
        switch status {
        case 200: nil
        case 429, 500...: .later
        default: .signedOut
        }
    }

    private func send(_ method: String, _ path: String, json: [String: Any]?) async throws -> (Data, HTTPURLResponse) {
        try await send(method, path, query: [:], body: json.map { try JSONSerialization.data(withJSONObject: $0) })
    }

    private func send(_ method: String, _ path: String, query: [String: String],
                      body: Data?, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        var url = base.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if method != "GET", let token = HTTPCookieStorage.shared.cookies(for: base)?
            .first(where: { $0.name == "csrf-token" })?.value {
            request.setValue(token, forHTTPHeaderField: "X-CSRF-Token")
        }
        do {
            let (data, response) = try await session.data(for: request)
            return (data, response as! HTTPURLResponse)
        } catch {
            throw Failure.transport(error)
        }
    }
}

/// Keeps a request where it is instead of following a redirect.
private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// The API's answer: `{data: T}`.
private struct Envelope<T: Decodable>: Decodable {
    let data: T
}

/// One exchange with Ani's agent (AniTurn in the site's openapi.yaml).
struct Turn: Decodable, Identifiable {
    let id: String
    let status: String
    let text: String
    let reply: String?
    let error: String?
    let actions: [Action]

    var open: Bool { status == "queued" || status == "running" }
}

/// A change her agent proposed; it is made only on the user's Confirm.
struct Action: Decodable, Identifiable {
    let id: String
    let kind: String
    let summary: String
    let status: String
    let error: String?
}

/// One run of async work shared by everyone who asks while it is under way;
/// the next ask after it ends starts a new run.
@MainActor
final class SingleFlight {
    private var running: Task<Void, Error>?

    func run(_ work: @escaping @MainActor () async throws -> Void) async throws {
        if let running { return try await running.value }
        let task = Task { try await work() }
        running = task
        defer { running = nil }
        try await task.value
    }
}
