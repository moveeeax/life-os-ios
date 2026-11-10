import Foundation
import Network
import Observation

/// The screens' way to the API, over `LifeOS.shared`: reads through the
/// answers kept on the phone (`AnswerStore`: a fresh one is served without
/// the server, an old one is the fallback without network), whether the
/// network is down, and the outbox of writes.
///
/// A screen model reads with `get` and writes with `outbox.send`; it learns
/// about a lost session through `onSignedOut` and about the outbox being sent
/// through `onDrained` (both set by `Shell`).
@MainActor
@Observable
final class Link {
    /// One call to the API: method, path, query, body, extra headers; the
    /// answer's bytes. `LifeOS.shared.call` in the app, a fake in tests.
    typealias Call = @MainActor (String, String, [String: String], Data?, [String: String]) async throws -> Data

    static let shared = Link()

    /// The last call failed for the network (or the server is not answering).
    private(set) var offline = false
    let outbox: Outbox
    /// Bumped by `forget()`: an answer or a send that began before it
    /// belongs to the data forgotten and is not kept.
    private(set) var generation = 0

    /// The session is gone and the saved login does not bring it back.
    @ObservationIgnored var onSignedOut: () -> Void = {}

    let call: Call
    private let store: AnswerStore
    /// Reads on the way, by key: a second read of the same answer waits for
    /// the first instead of asking the server again.
    private var inflight: [String: Task<Data, Error>] = [:]
    private let now: () -> Date
    private let defaults: UserDefaults
    private let path = NWPathMonitor()

    /// The app's link: the API through `LifeOS.shared`, the answers in
    /// Caches, the outbox in Application Support. Tests pass their own.
    init(call: @escaping Call = { try await LifeOS.shared.call($0, $1, query: $2, body: $3, headers: $4) },
         cache: URL = URL.cachesDirectory.appending(path: "answers.sqlite"),
         outbox file: URL = URL.applicationSupportDirectory.appending(path: "outbox.json"),
         defaults: UserDefaults = .standard, watch: Bool = true, now: @escaping () -> Date = { .now }) {
        self.call = call
        self.store = AnswerStore(file: cache)
        self.defaults = defaults
        self.now = now
        outbox = Outbox(file: file)
        outbox.link = self
        store.prune(before: now().addingTimeInterval(-7 * 24 * 3600))
        guard watch else { return }
        // The answers of the API were files in Caches/api before the store.
        try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "api", directoryHint: .isDirectory))
        // Every write the server takes, from the outbox or straight from a
        // screen (the sheet, the workout, Ani's actions), marks old what it changes.
        LifeOS.shared.onWrite = { [weak self] path in self?.touched(path) }
        path.pathUpdateHandler = { [weak self] p in
            guard p.status == .satisfied else { return }
            Task { @MainActor in self?.outbox.flush() }
        }
        path.start(queue: .main)
    }

    /// A read whose answer is `{data: T}`. An answer kept on the phone and
    /// younger than its path's `Freshness.maxAge` comes back without the
    /// server; `fresh` asks the server anyway ("Повторить"). Without network
    /// the last answer of the same path and query comes back however old (and
    /// `offline` is set); without one the error is thrown.
    func get<T: Decodable & Sendable>(_ path: String, _ query: [String: String] = [:],
                                      fresh: Bool = false) async throws -> T {
        let key = Self.key(path, query)
        let kept = store.get(key)
        if !fresh, let kept, now().timeIntervalSince(kept.at) < Freshness.maxAge(path),
           let value = try? Wire.decode(T.self, from: kept.body) {
            store.seen(key, at: now())
            return value
        }
        let started = generation
        do {
            let body = try await fetch(key, path, query)
            let value = try Wire.decode(T.self, from: body)
            // Forgotten while it was on the way: the answer is the old
            // account's and stays off the disk.
            if started == generation { store.put(body, key: key, path: path, at: now()) }
            reached()
            return value
        } catch let failure as LifeOS.Failure {
            switch failure {
            case .signedOut:
                onSignedOut()
            case .transport, .api(500..., _, _):
                offline = true
                if let kept, let value = try? Wire.decode(T.self, from: kept.body) { return value }
            case .api:
                break
            }
            throw failure
        }
    }

    /// One trip to the server per answer: reads of the same key made while
    /// one is on the way share it.
    private func fetch(_ key: String, _ path: String, _ query: [String: String]) async throws -> Data {
        if let running = inflight[key] { return try await running.value }
        let call = self.call
        let task = Task { try await call("GET", path, query, nil, [:]) }
        inflight[key] = task
        defer { inflight[key] = nil }
        return try await task.value
    }

    nonisolated static func key(_ path: String, _ query: [String: String]) -> String {
        path + "?" + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
    }

    /// The server has taken a write to `path`: the answers it changes go old.
    func touched(_ path: String) {
        if let paths = Freshness.touched(by: path) { store.stale(paths) } else { store.staleAll() }
    }

    /// Every kept answer goes old: the next reads ask the server.
    func staleAll() { store.staleAll() }

    /// A call went through: the network is back, and what waits is sent.
    func reached() {
        offline = false
        if !outbox.pending.isEmpty { outbox.flush() }
    }

    func lost() { offline = true }

    /// The OfflineStrip's "Повторить".
    func retry() {
        outbox.flush()
    }

    /// Drops the cache, the outbox and whose they were.
    func forget() {
        generation += 1
        inflight.removeAll()
        store.clear()
        outbox.clear()
        offline = false
        owner = nil
    }

    // MARK: Whose data

    /// The email of the person whose cache and outbox are on disk; nil when
    /// nobody's (or not known, as before this was kept).
    var owner: String? {
        get { defaults.string(forKey: "data-owner") }
        set { defaults.set(newValue, forKey: "data-owner") }
    }

    /// Someone has signed in: another person's cache and queued writes (or
    /// ones whose owner is not known) are dropped before anything is sent.
    func adopt(_ email: String) {
        let who = Self.normalized(email)
        if Self.mustForget(owner: owner, signingIn: who) { forget() }
        owner = who
    }

    nonisolated static func mustForget(owner: String?, signingIn email: String) -> Bool {
        owner.map(normalized) != normalized(email)
    }

    nonisolated static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// One write to the API, kept until the server takes it. `effect` says what it
/// changes on screen, so a screen reloaded before the write is sent still
/// shows it (see `Outbox.effects`).
struct Write: Codable, Identifiable, Sendable {
    var id = UUID()
    let method: String
    let path: String
    var query: [String: String] = [:]
    var body: Data?
    var effect: Effect?

    init(_ method: String, _ path: String, query: [String: String] = [:],
         json: [String: Any]? = nil, effect: Effect? = nil) {
        self.method = method
        self.path = path
        self.query = query
        self.body = json.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
        self.effect = effect
    }
}

/// What a write changes on screen. Each section adds its own cases.
enum Effect: Codable, Equatable, Sendable {
    /// A habit ticked (`on`) or unticked by hand on a day.
    case habitCheck(habit: String, date: String, on: Bool)
    /// An amount added to a habit's day (water).
    case habitAdd(habit: String, date: String, value: Double)
    /// Water added to a day, in ml.
    case water(date: String, ml: Int)
    /// A diary entry written to a meal (breakfast, lunch, snack, dinner).
    /// Fat and carbs are absent in writes queued before they were sent along.
    case foodEntry(date: String, meal: String, name: String, kcal: Double, proteinG: Double,
                   fatG: Double? = nil, carbsG: Double? = nil)
    /// A workout set written with its client id (PUT workout/sets/{setId});
    /// `position` counts from 1.
    case set(sessionExerciseId: String, setId: String, position: Int, weightKg: Double?, reps: Int?)
    /// Girths measured by hand on a day (POST fitness/measurements), by
    /// their API keys: waist_cm, chest_cm, hips_cm, neck_cm, arm_cm, thigh_cm.
    case measurement(date: String, values: [String: Double])
    /// A task closed (`done`) or opened again.
    case taskStatus(id: String, done: Bool)
    /// A task's card edited: the fields it sends, `due` nil clears the day.
    case taskEdit(id: String, title: String, nextStep: String, note: String, due: String?)
    case taskDeleted(id: String)
    /// A thought put in the inbox, under the id of its write.
    case inboxAdded(id: String, text: String)
    case inboxArchived(id: String)
    /// A note written (`id` nil: a new one, shown under `tempId` until sent).
    case noteSaved(id: String?, tempId: String, title: String, body: String, topic: String)
    case noteDeleted(id: String)
    /// A number goal's value on a day (one a day: a second replaces it).
    case goalCheckin(goal: String, date: String, value: Double)
    /// A moment written into a trip.
    case tripMoment(trip: String, tempId: String, date: String, text: String, place: String)
    /// An income or an expense of the practice, shown under `tempId` until sent.
    case freelanceEntry(tempId: String, kind: String, date: String, amount: Double, currency: String,
                       client: String?, deal: String?, note: String)
    /// A deal moved to another stage.
    case dealStage(id: String, stage: String)
    /// A next step of a deal: a task with its deal_id.
    case dealStep(deal: String, tempId: String, title: String)
    /// A project or a course moved to another status.
    case projectStatus(id: String, status: String)
    /// A step of a project or a course: a task with its project_id.
    case projectStep(project: String, tempId: String, title: String, area: String)
    /// The day's focus set (`ref` a task or goal id, or `text` a line), ticked, or taken off.
    case focusSet(date: String, kind: String, ref: String?, text: String?)
    case focusDone(date: String, done: Bool)
    case focusCleared(date: String)
}

/// Writes made in the moment: shown at once by the screen that made them,
/// sent in order in the background, kept on disk until the server takes
/// them. Without network they wait and are sent again when the network comes
/// back, on "Повторить" and every so often; a write the server refuses (4xx)
/// is dropped, its reason kept in `refused` for the screen in front, and the
/// screens reload to show what the server has.
///
/// Each write carries `Idempotency-Key: <its id>`, the same on every try, so
/// a server that keeps the keys answers a repeat once (life-os-cpp
/// src/security/Idempotency.hpp). Without that the same write can reach the
/// server twice when the answer to the first try is lost: writes by id (PUT)
/// are safe; adds (POST .../add) are not, so keep them small.
@MainActor
@Observable
final class Outbox {
    private(set) var pending: [Write] = []
    /// Why the last write the server refused was not taken; cleared by the
    /// next write it takes, or by a tap on the line that says it.
    private(set) var refused: String?
    /// A drain is running.
    private(set) var sending = false

    /// Called on the main actor when the queue has been sent (or a write
    /// refused): the screens reload.
    @ObservationIgnored var onDrained: () -> Void = {}
    @ObservationIgnored weak var link: Link?

    private var again: Task<Void, Never>?
    private var delay: Duration = .seconds(5)
    private let file: URL

    init(file: URL) {
        self.file = file
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([Write].self, from: data) {
            pending = saved
        }
    }

    /// Queues a write and starts sending.
    func send(_ write: Write) {
        pending.append(write)
        save()
        flush()
    }

    /// What the queued writes change on screen. The write being sent stays
    /// in until the server has taken it: dropped earlier, a reload that comes
    /// back before the server has it would show the screen without it.
    var effects: [Effect] { pending.filter { !applied.contains($0.id) }.compactMap(\.effect) }

    /// Queued writes the server has already applied while their answer is
    /// still on the way (GET idempotency/seen): laid over a screen that
    /// already has them, they would count twice.
    private(set) var applied: Set<UUID> = []

    /// Asks the server which queued writes it has applied. A server without
    /// the route (or no network) leaves the overlay as it was.
    func checkApplied() async {
        guard let link else { return }
        let ids = pending.prefix(100).map(\.id)
        guard !ids.isEmpty else { applied = []; return }
        let keys = ids.map(\.uuidString).joined(separator: ",")
        guard let data = try? await link.call("GET", "idempotency/seen", ["keys": keys], nil, [:]),
              let seen = try? Wire.decode([String].self, from: data) else { return }
        let still = Set(pending.map(\.id))
        applied = Set(seen.compactMap(UUID.init(uuidString:))).intersection(still)
    }

    func flush() {
        guard !sending, !pending.isEmpty, link != nil else { return }
        again?.cancel()
        sending = true
        Task { await drain() }
    }

    func clear() {
        again?.cancel()
        pending = []
        applied = []
        refused = nil
        save()
    }

    /// The tap on the line that says a write was refused.
    func dismissRefused() { refused = nil }

    /// Idempotency-Key with the write's id: one key for all its tries.
    nonisolated static func headers(_ write: Write) -> [String: String] {
        ["Idempotency-Key": write.id.uuidString]
    }

    private func drain() async {
        defer { sending = false }
        guard let link else { return }
        let started = link.generation
        var changed = false
        while let write = pending.first {
            do {
                _ = try await link.call(write.method, write.path, write.query, write.body, Self.headers(write))
                // Forgotten while it was on the way: the queue is someone
                // else's now and is not touched.
                guard started == link.generation else { return }
                link.touched(write.path)
                pending.removeFirst()
                applied.remove(write.id)
                save()
                changed = true
                refused = nil
                delay = .seconds(5)
                link.reached()
            } catch let failure as LifeOS.Failure {
                guard started == link.generation else { return }
                switch failure {
                case .transport, .api(500..., _, _), .api(429, _, _),
                     // The same key is being handled by another try.
                     .api(409, "idempotency_key_in_progress", _):
                    link.lost()
                    retryLater()
                    if changed { onDrained() }
                    return
                case .signedOut:
                    link.onSignedOut()
                    return
                case let .api(_, code, message):
                    refused = message.isEmpty ? code : message
                    pending.removeFirst()
                    save()
                    changed = true
                }
            } catch {
                guard started == link.generation else { return }
                pending.removeFirst()
                save()
                changed = true
            }
        }
        if changed { onDrained() }
    }

    private func retryLater() {
        let wait = delay
        delay = min(delay * 2, .seconds(60))
        again = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(pending) { try? data.write(to: file, options: .atomic) }
    }
}
