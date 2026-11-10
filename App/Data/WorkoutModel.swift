import Foundation
import Observation

/// The workout in the moment: the session at hand, its exercises with the
/// sets done and the sets to come, the rest after a set.
///
/// Sources (life-os-cpp/docs/openapi.yaml): POST workout/sessions (start;
/// 409 session_active when one runs), GET workout/sessions/active and
/// GET workout/sessions/{id} (the session with previous sets), PUT
/// workout/sets/{id} (a set by the client's id, through the outbox), PATCH
/// workout/sessions/{id} with `finish` and GET workout/readiness.
@MainActor
@Observable
final class WorkoutModel {
    /// One set on screen: done (from the server or still in the outbox) or
    /// to come, with the weight and reps it is offered with.
    struct SetRow: Identifiable, Equatable {
        let id: String
        /// From 1, as the API counts.
        let position: Int
        var weightKg: Double?
        var reps: Int?
        var done: Bool
    }

    /// One exercise of the session.
    struct Row: Identifiable, Equatable {
        /// The session exercise.
        let id: String
        let title: String
        /// "прошлый: 80 × 8, 80 × 8, 80 × 7".
        let last: String
        var sets: [SetRow]
        /// Seconds of rest after a set.
        var rest: Int = 120
        /// Neither a target nor a previous session: always one more set to
        /// offer, so it does not hold the place of the exercise at hand once
        /// a set is done.
        var open = false

        /// The first set not done yet.
        var next: SetRow? { sets.first { !$0.done } }
    }

    static let needsNetwork = "Нужна сеть, чтобы начать тренировку"

    private(set) var session: WorkoutSession?
    /// Counts the sessions found finished elsewhere (on the site): the screen closes on each.
    private(set) var endedElsewhere = 0
    private(set) var phase: Phase = .shown
    /// Why there is no session on screen, when start or resume failed.
    private(set) var problem: String?
    private(set) var readiness: BodyModel.Readiness?
    /// Seconds of the rest left; 0 without a rest.
    private(set) var restLeft = 0
    private(set) var restTotal = 120

    private let demo: Bool
    /// The design's rows, shown with -demo 1 instead of a session.
    private var demoRows: [Row]?
    /// The sets logged here for this session: shown until the server's
    /// session has them, even after the outbox has sent them.
    private var logged: [Effect] = []
    private var ticker: Task<Void, Never>?
    /// The exercise tapped last.
    private var chosen: Row.ID?

    init(demo: Bool) {
        self.demo = demo
        if demo {
            demoRows = Self.demoRows
            readiness = BodyModel.Snapshot.demo.readiness
            restLeft = 74
            restTotal = 120
        }
    }

    // MARK: What the screen draws

    var exercises: [Row] {
        if let demoRows { return demoRows }
        guard let session else { return [] }
        return Self.rows(session, effects: logged + Link.shared.outbox.effects)
    }

    /// A session (or the design's) is on screen, with exercises or not.
    var running: Bool { demoRows != nil || session != nil }

    /// The exercise at hand (see `current(_:chosen:)`).
    var current: Row.ID? { Self.current(exercises, chosen: chosen) }

    /// A tap on an exercise's card makes it the one at hand.
    func choose(_ exercise: Row.ID) { chosen = exercise }

    /// The exercise tapped last while it has a set to come; else the first
    /// with a set to come, passing an open exercise that has a set done;
    /// else the first open one.
    nonisolated static func current(_ rows: [Row], chosen: Row.ID?) -> Row.ID? {
        if let chosen, rows.first(where: { $0.id == chosen })?.next != nil { return chosen }
        let started = { (r: Row) in r.open && r.sets.contains(where: \.done) }
        return (rows.first { $0.next != nil && !started($0) } ?? rows.first { $0.next != nil })?.id
    }

    /// "Ноги", "18:34 · 23 мин".
    func header(at now: Date = .now) -> (name: String, note: String) {
        if demoRows != nil { return ("Ноги", "18:34 · 23 мин") }
        guard let session, let start = Day.moment(session.startedAt) else { return (session?.name ?? "", "") }
        let minutes = max(0, Int(now.timeIntervalSince(start) / 60))
        return (session.name, Day.clock(start) + " · " + Words.duration(minutes))
    }

    var header: (name: String, note: String) { header() }

    // MARK: Session

    /// Starts a session from the routine (an empty one without); when one is
    /// already running, that one is resumed. Needs the network.
    func start(routineId: String?) async throws {
        guard !demo else { return }
        if session == nil { phase = .loading }
        problem = nil
        defer { phase = .shown }
        let body = try JSONSerialization.data(withJSONObject: ["routine_id": routineId as Any? ?? NSNull()])
        do {
            let data = try await LifeOS.shared.call("POST", "workout/sessions", body: body)
            Link.shared.reached()
            show(try Wire.decode(WorkoutSession.self, from: data))
            await loadReadiness()
        } catch let LifeOS.Failure.api(status, code, _) where status == 409 && code == "session_active" {
            await resumeActive()
        } catch {
            fail(error)
            throw error
        }
    }

    /// Opens the session by id (the last answer of it without network).
    func resume(sessionId: String, fresh: Bool = false) async {
        guard !demo else { return }
        if session?.id != sessionId { phase = .loading }
        problem = nil
        defer { phase = .shown }
        do {
            let s: WorkoutSession = try await Link.shared.get("workout/sessions/\(sessionId)", fresh: fresh)
            if s.finishedAt == nil { show(s) } else { clear(); endedElsewhere += 1 }
            await loadReadiness()
        } catch {
            fail(error)
        }
    }

    /// The session the server has running, if any.
    func resumeActive() async {
        guard !demo else { return }
        do {
            let s: WorkoutSession? = try await Link.shared.get("workout/sessions/active")
            if let s { show(s) } else {
                let had = session != nil
                clear()
                if had { endedElsewhere += 1 }
            }
            await loadReadiness()
        } catch {
            fail(error)
        }
    }

    /// An exercise added to the session at hand (the server answers the
    /// session); it becomes the exercise at hand. Needs the network.
    func add(exercise: ExerciseItem) async throws {
        if demo {
            let row = Row(id: "demo-" + exercise.id, title: exercise.name, last: "первый раз",
                          sets: [SetRow(id: "demo-\(exercise.id)#1", position: 1, weightKg: nil, reps: nil, done: false)],
                          open: true)
            demoRows?.append(row)
            chosen = row.id
            return
        }
        guard let session else { return }
        let body = try JSONSerialization.data(withJSONObject: ["exercise_id": exercise.id])
        do {
            _ = try await LifeOS.shared.call("POST", "workout/sessions/\(session.id)/exercises", body: body)
        } catch {
            fail(error)
            throw error
        }
        Link.shared.touched("workout/sessions")
        await resume(sessionId: session.id, fresh: true)
        chosen = self.session?.exercises.first { $0.exerciseId == exercise.id && $0.sets.isEmpty }?.id ?? chosen
    }

    /// An exercise taken out of the session, with its sets.
    func remove(exercise: Row.ID) async {
        if demo { demoRows?.removeAll { $0.id == exercise }; return }
        guard let session else { return }
        do {
            _ = try await LifeOS.shared.call("DELETE", "workout/sessions/\(session.id)/exercises/\(exercise)")
        } catch {
            fail(error)
            return
        }
        Link.shared.touched("workout/sessions")
        if chosen == exercise { chosen = nil }
        await resume(sessionId: session.id, fresh: true)
    }

    /// The session again, after the outbox has sent its sets.
    func reload() async {
        if let id = session?.id { await resume(sessionId: id) }
    }

    /// Finishes the session now. Needs the network.
    func finish() async throws {
        guard !demo else { stopRest(); return }
        guard let session else { return }
        Link.shared.outbox.flush()
        // The sets still in the outbox go first: a finished session would
        // take them as late, or refuse them.
        let mine = Set(session.exercises.map(\.id))
        for _ in 0..<50 {
            let waiting = Link.shared.outbox.effects.contains { e in
                if case let .set(exercise, _, _, _, _) = e { return mine.contains(exercise) }
                return false
            }
            guard waiting else { break }
            try await Task.sleep(for: .milliseconds(300))
        }
        let body = try JSONSerialization.data(withJSONObject: ["finish": true])
        do {
            _ = try await LifeOS.shared.call("PATCH", "workout/sessions/\(session.id)", body: body)
            Link.shared.reached()
        } catch let failure as LifeOS.Failure {
            if case .transport = failure { Link.shared.lost() }
            throw failure
        }
        clear()
    }

    // MARK: Sets

    /// The next set of the exercise as offered: "Как в прошлый раз".
    func logNext(exercise: Row.ID) {
        guard let next = exercises.first(where: { $0.id == exercise })?.next else { return }
        log(exercise: exercise, weightKg: next.weightKg, reps: next.reps)
    }

    /// The next set of the exercise done with this weight and reps: shown at
    /// once, sent through the outbox by an id made here once, so a retry
    /// writes the same set again; the rest starts.
    func log(exercise: Row.ID, weightKg: Double?, reps: Int?) {
        guard let row = exercises.first(where: { $0.id == exercise }), let next = row.next else { return }
        if demo {
            guard var rows = demoRows, let i = rows.firstIndex(where: { $0.id == exercise }),
                  let s = rows[i].sets.firstIndex(where: { !$0.done }) else { return }
            rows[i].sets[s] = SetRow(id: next.id, position: next.position, weightKg: weightKg, reps: reps, done: true)
            demoRows = rows
            startRest(row.rest)
            return
        }
        let id = UUID().uuidString.lowercased()
        let effect = Effect.set(sessionExerciseId: exercise, setId: id, position: next.position,
                                weightKg: weightKg, reps: reps)
        logged.append(effect)
        Link.shared.outbox.send(Write("PUT", "workout/sets/\(id)", json: [
            "session_exercise_id": exercise,
            "position": next.position,
            "kind": "work",
            "weight_kg": weightKg as Any? ?? NSNull(),
            "reps": reps as Any? ?? NSNull(),
            "completed_at": ISO8601DateFormatter().string(from: .now),
        ], effect: effect))
        startRest(row.rest)
    }

    // MARK: Rest

    func skipRest() { stopRest() }

    /// Counts down from `seconds`, once a second, to zero. A set logged
    /// before the end starts it over.
    private func startRest(_ seconds: Int) {
        ticker?.cancel()
        restTotal = seconds
        restLeft = seconds
        guard seconds > 0 else { ticker = nil; return }
        let end = ContinuousClock.now + .seconds(seconds)
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let left = end - ContinuousClock.now
                self.restLeft = max(0, Int(left.components.seconds) + (left.components.attoseconds > 0 ? 1 : 0))
                if self.restLeft == 0 { self.ticker = nil; return }
            }
        }
    }

    private func stopRest() {
        ticker?.cancel()
        ticker = nil
        restLeft = 0
    }

    // MARK: Inside

    private func show(_ s: WorkoutSession) {
        if session?.id != s.id {
            logged = []
            chosen = nil
            stopRest()
        } else {
            logged = Self.pruned(logged, pending: Link.shared.outbox.effects)
        }
        session = s
        problem = nil
    }

    /// The sets logged here that still wait in the outbox. The rest were
    /// either taken (the server's session has them now) or refused (4xx,
    /// dropped by the outbox), and neither should be drawn from here again.
    nonisolated static func pruned(_ logged: [Effect], pending: [Effect]) -> [Effect] {
        let waiting = Set(pending.compactMap { e -> String? in
            if case let .set(_, id, _, _, _) = e { return id } else { return nil }
        })
        return logged.filter { e in
            if case let .set(_, id, _, _, _) = e { return waiting.contains(id) } else { return false }
        }
    }

    private func clear() {
        session = nil
        logged = []
        chosen = nil
        stopRest()
    }

    private func fail(_ error: Error) {
        guard session == nil else { return }
        if case LifeOS.Failure.api(_, _, let message) = error, !message.isEmpty {
            problem = message
        } else {
            problem = Self.needsNetwork
        }
    }

    private func loadReadiness() async {
        if let r: WorkoutReadiness = try? await Link.shared.get("workout/readiness") {
            readiness = BodyModel.readiness(r)
        }
    }

    // MARK: Building the rows

    /// The exercises in order. Each has `max(target_sets ?? previous_sets.count,
    /// done)` sets: the done ones from the server and from the outbox (an id
    /// the server already has is not shown twice), then the ones to come with
    /// the weight and reps of the previous session's set at that position,
    /// else of the last set done, else the target's lowest reps without a
    /// weight. An exercise with neither a target nor a previous session
    /// always offers one more set.
    nonisolated static func rows(_ s: WorkoutSession, effects: [Effect]) -> [Row] {
        s.exercises.sorted { $0.position < $1.position }.map { e in
            var done = e.sets.map { SetRow(id: $0.id, position: $0.position, weightKg: $0.weightKg, reps: $0.reps, done: true) }
            var seen = Set(done.map(\.id))
            for effect in effects {
                guard case let .set(exercise, id, position, kg, reps) = effect,
                      exercise == e.id, !seen.contains(id) else { continue }
                seen.insert(id)
                done.append(SetRow(id: id, position: position, weightKg: kg, reps: reps, done: true))
            }
            done.sort { $0.position < $1.position }

            let planned = e.targetSets ?? e.previousSets.count
            let count = planned == 0 ? done.count + 1 : max(planned, done.count)
            var sets = done
            var top = done.map(\.position).max() ?? 0
            while sets.count < count {
                top += 1
                let kg: Double?, reps: Int?
                if let p = e.previousSets.first(where: { $0.position == top }) {
                    (kg, reps) = (p.weightKg, p.reps)
                } else if let d = done.last {
                    (kg, reps) = (d.weightKg, d.reps)
                } else {
                    (kg, reps) = (nil, e.targetRepsMin)
                }
                sets.append(SetRow(id: "\(e.id)#\(top)", position: top, weightKg: kg, reps: reps, done: false))
            }
            return Row(id: e.id, title: e.exerciseName, last: last(e.previousSets), sets: sets,
                       rest: e.restSeconds ?? 120, open: planned == 0)
        }
    }

    /// "прошлый: 80 × 8, 80 × 8, 80 × 7"; the same set every time is
    /// "прошлый: 70 × 10 × 3"; nothing before is "первый раз".
    nonisolated static func last(_ previous: [WorkoutSession.PreviousSet]) -> String {
        guard let first = previous.first else { return "первый раз" }
        func set(_ p: WorkoutSession.PreviousSet) -> String {
            switch (p.weightKg, p.reps) {
            case let (kg?, reps?): Num.trim(kg) + " × \(reps)"
            case let (kg?, nil): Num.trim(kg) + " кг"
            case let (nil, reps?): "× \(reps)"
            case (nil, nil): "—"
            }
        }
        let same = previous.allSatisfy { $0.weightKg == first.weightKg && $0.reps == first.reps }
        if same && previous.count > 1 { return "прошлый: " + set(first) + " × \(previous.count)" }
        return "прошлый: " + previous.map(set).joined(separator: ", ")
    }

    /// The leg day the design was drawn on.
    private static let demoRows: [Row] = {
        func sets(_ e: String, _ s: [(Double, Int, Bool)]) -> [SetRow] {
            s.enumerated().map { i, x in SetRow(id: "\(e)#\(i + 1)", position: i + 1, weightKg: x.0, reps: x.1, done: x.2) }
        }
        return [
            Row(id: "squat", title: "Присед со штангой", last: "прошлый: 80 × 8, 80 × 8, 80 × 7",
                sets: sets("squat", [(60, 10, true), (80, 8, true), (80, 8, false), (80, 8, false)])),
            Row(id: "rdl", title: "Румынская тяга", last: "прошлый: 70 × 10 × 3",
                sets: sets("rdl", [(70, 10, false), (70, 10, false), (70, 10, false)])),
            Row(id: "lunge", title: "Выпады", last: "прошлый: 16 × 12 × 3",
                sets: sets("lunge", [(16, 12, false), (16, 12, false), (16, 12, false)])),
        ]
    }()
}
