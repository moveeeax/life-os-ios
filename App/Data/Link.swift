import Foundation
import Network
import Observation

/// The screens' way to the API, over `LifeOS.shared`: reads with the last
/// answer kept on disk (so a screen without network shows what it showed
/// before), whether the network is down, and the outbox of writes.
///
/// A screen model reads with `get` and writes with `outbox.send`; it learns
/// about a lost session through `onSignedOut` and about the outbox being sent
/// through `onDrained` (both set by `Shell`).
@MainActor
@Observable
final class Link {
    static let shared = Link()

    /// The last call failed for the network (or the server is not answering).
    private(set) var offline = false
    let outbox = Outbox()

    /// The session is gone and the saved login does not bring it back.
    @ObservationIgnored var onSignedOut: () -> Void = {}

    private let cache = Cache()
    private let path = NWPathMonitor()

    private init() {
        outbox.link = self
        path.pathUpdateHandler = { [weak self] p in
            guard p.status == .satisfied else { return }
            Task { @MainActor in self?.outbox.flush() }
        }
        path.start(queue: .main)
    }

    /// A read whose answer is `{data: T}`. Without network the last answer of
    /// the same path and query comes back (and `offline` is set); without one
    /// the error is thrown.
    func get<T: Decodable & Sendable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        let key = path + "?" + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        do {
            let body = try await LifeOS.shared.call("GET", path, query: query)
            let value = try Wire.decode(T.self, from: body)
            cache.put(body, for: key)
            reached()
            return value
        } catch let failure as LifeOS.Failure {
            switch failure {
            case .signedOut:
                onSignedOut()
            case .transport, .api(500..., _, _):
                offline = true
                if let body = cache.get(key), let value = try? Wire.decode(T.self, from: body) { return value }
            case .api:
                break
            }
            throw failure
        }
    }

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

    func forget() {
        cache.clear()
        outbox.clear()
        offline = false
    }
}

/// Raw answers by path and query, in Caches.
private struct Cache {
    private let dir = URL.cachesDirectory.appending(path: "api", directoryHint: .isDirectory)

    func get(_ key: String) -> Data? { try? Data(contentsOf: file(key)) }

    func put(_ data: Data, for key: String) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: .atomic)
    }

    func clear() { try? FileManager.default.removeItem(at: dir) }

    private func file(_ key: String) -> URL {
        let name = key.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return dir.appending(path: String(name.suffix(180)) + ".json")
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
    case foodEntry(date: String, meal: String, name: String, kcal: Double, proteinG: Double)
    /// A workout set written with its client id (PUT workout/sets/{setId});
    /// `position` counts from 1.
    case set(sessionExerciseId: String, setId: String, position: Int, weightKg: Double?, reps: Int?)
    /// Girths measured by hand on a day (POST fitness/measurements), by
    /// their API keys: waist_cm, chest_cm, hips_cm, neck_cm, arm_cm, thigh_cm.
    case measurement(date: String, values: [String: Double])
}

/// Writes made in the moment: shown at once by the screen that made them,
/// sent in order in the background, kept on disk until the server takes
/// them. Without network they wait and are sent again when the network comes
/// back, on "Повторить" and every so often; a write the server refuses (4xx)
/// is dropped, and the screens reload to show what the server has.
///
/// A write is sent at least once: the same write can reach the server twice
/// when the answer to the first try is lost. Writes by id (PUT) are safe;
/// adds (POST .../add) are not, so keep them small.
@MainActor
@Observable
final class Outbox {
    private(set) var pending: [Write] = []
    /// What the last refused write was, for a screen that wants to say it.
    private(set) var refused: String?

    /// Called on the main actor when the queue has been sent (or a write
    /// refused): the screens reload.
    @ObservationIgnored var onDrained: () -> Void = {}
    @ObservationIgnored weak var link: Link?

    private var sending = false
    private var again: Task<Void, Never>?
    private var delay: Duration = .seconds(5)
    private let file = URL.applicationSupportDirectory.appending(path: "outbox.json")

    init() {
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

    var effects: [Effect] { pending.compactMap(\.effect) }

    func flush() {
        guard !sending, !pending.isEmpty else { return }
        again?.cancel()
        sending = true
        Task { await drain() }
    }

    func clear() {
        pending = []
        save()
    }

    private func drain() async {
        defer { sending = false }
        var changed = false
        while let write = pending.first {
            do {
                _ = try await LifeOS.shared.call(write.method, write.path, query: write.query, body: write.body)
                pending.removeFirst()
                save()
                changed = true
                delay = .seconds(5)
                link?.reached()
            } catch let failure as LifeOS.Failure {
                switch failure {
                case .transport, .api(500..., _, _), .api(429, _, _):
                    link?.lost()
                    retryLater()
                    if changed { onDrained() }
                    return
                case .signedOut:
                    link?.onSignedOut()
                    return
                case let .api(_, code, message):
                    refused = message.isEmpty ? code : message
                    pending.removeFirst()
                    save()
                    changed = true
                }
            } catch {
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
