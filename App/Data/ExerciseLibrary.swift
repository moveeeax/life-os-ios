import Foundation
import Observation

// MARK: Wire (life-os-cpp src/api/WorkoutController.cpp, repositories/workout)

/// An exercise of the library or one's own.
struct ExerciseItem: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    /// library or custom.
    let source: String
    let name: String
    let category: String?
    let equipment: String?
    let primaryMuscles: [String]?
    /// weight_reps, bodyweight_reps, duration or distance_duration.
    let trackingMode: String
}

/// GET workout/routines/{id}: a routine with its exercises and targets.
struct RoutineDetail: Decodable, Sendable, Equatable {
    struct Item: Decodable, Sendable, Equatable, Identifiable {
        let exerciseId: String
        let exerciseName: String
        var targetSets: Int?
        var targetRepsMin: Int?
        var targetRepsMax: Int?
        var restSeconds: Int?
        let trackingMode: String?
        /// A routine may hold the same exercise twice; the editor keys rows by this.
        var key = UUID()

        var id: UUID { key }

        enum CodingKeys: String, CodingKey {
            case exerciseId, exerciseName, targetSets, targetRepsMin, targetRepsMax, restSeconds, trackingMode
        }
    }

    let id: String
    var name: String
    var weekday: Int?
    var note: String?
    var exercises: [Item]
}

// MARK: Model

/// The exercises to pick from (the server's library and one's own) and the
/// routines to edit.
///
/// Sources: GET workout/exercises {q, limit}, GET workout/routines/{id}.
/// Online at once: POST workout/exercises {name, tracking_mode}, PUT
/// workout/routines/{id} (a new one under an id made here), DELETE
/// workout/routines/{id}, POST and DELETE workout/sessions/{id}/exercises.
@MainActor
@Observable
final class ExerciseLibrary {
    nonisolated static let modes = ["weight_reps", "bodyweight_reps", "duration", "distance_duration"]

    private(set) var results: [ExerciseItem] = []
    private(set) var searching = false
    private(set) var busy = false
    private(set) var problem: String?

    private let demo: Bool
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo { results = Self.demoExercises }
    }

    /// The exercises matching `q` (all of them, by name, for an empty one).
    func search(_ q: String) async {
        let q = q.trimmingCharacters(in: .whitespaces)
        if demo {
            results = q.isEmpty ? Self.demoExercises
                : Self.demoExercises.filter { $0.name.lowercased().contains(q.lowercased()) }
            return
        }
        let ticket = UUID()
        self.ticket = ticket
        searching = true
        defer { if ticket == self.ticket { searching = false } }
        // Typing: wait a moment for the next letter.
        if !q.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        guard ticket == self.ticket else { return }
        var query = ["limit": "60"]
        if !q.isEmpty { query["q"] = q }
        let list: [ExerciseItem]? = try? await Link.shared.get("workout/exercises", query)
        guard ticket == self.ticket else { return }
        if let list { results = list }
    }

    /// One's own exercise; nil when the server refused it.
    func create(name: String, mode: String) async -> ExerciseItem? {
        if demo {
            return ExerciseItem(id: UUID().uuidString, source: "custom", name: name, category: nil, equipment: nil,
                                primaryMuscles: [], trackingMode: mode)
        }
        return await run {
            let made: ExerciseItem = try await self.ask("POST", "workout/exercises",
                                                        ["name": name.trimmingCharacters(in: .whitespaces),
                                                         "tracking_mode": mode])
            Link.shared.touched("workout/exercises")
            return made
        }
    }

    func routine(_ id: String) async -> RoutineDetail? {
        if demo { return Self.demoRoutine }
        return try? await Link.shared.get("workout/routines/\(id)", fresh: true)
    }

    /// The routine as edited, under its id (a new one has an id made here).
    func save(_ r: RoutineDetail) async -> Bool {
        guard !demo else { return true }
        let ok: Bool? = await run {
            var json: [String: Any] = [
                "name": r.name.trimmingCharacters(in: .whitespaces),
                "weekday": r.weekday.map { $0 as Any } ?? NSNull(),
                "note": r.note ?? "",
            ]
            json["exercises"] = r.exercises.map { e -> [String: Any] in
                var item: [String: Any] = ["exercise_id": e.exerciseId]
                if let v = e.targetSets { item["target_sets"] = v }
                if let v = e.targetRepsMin { item["target_reps_min"] = v }
                if let v = e.targetRepsMax { item["target_reps_max"] = v }
                if let v = e.restSeconds { item["rest_seconds"] = v }
                return item
            }
            let _: RoutineDetail = try await self.ask("PUT", "workout/routines/\(r.id)", json)
            Link.shared.touched("workout/routines")
            return true
        }
        return ok ?? false
    }

    func delete(routine id: String) async -> Bool {
        guard !demo else { return true }
        let ok: Bool? = await run {
            _ = try await LifeOS.shared.call("DELETE", "workout/routines/\(id)")
            Link.shared.touched("workout/routines")
            return true
        }
        return ok ?? false
    }

    private func run<T>(_ work: () async throws -> T) async -> T? {
        busy = true
        problem = nil
        defer { busy = false }
        do { return try await work() } catch {
            problem = SettingsModel.say(error)
            return nil
        }
    }

    private func ask<T: Decodable>(_ method: String, _ path: String, _ json: [String: Any]) async throws -> T {
        let body = try JSONSerialization.data(withJSONObject: json)
        return try Wire.decode(T.self, from: try await LifeOS.shared.call(method, path, body: body))
    }

    // MARK: Words

    nonisolated static func modeTitle(_ m: String) -> String {
        switch m {
        case "weight_reps": "Вес и повторы"
        case "bodyweight_reps": "Повторы"
        case "duration": "Время"
        case "distance_duration": "Дистанция"
        default: m
        }
    }

    /// The library's muscle names (free-exercise-db) in Russian; others as they are.
    nonisolated static func muscle(_ m: String) -> String {
        let names = [
            "abdominals": "пресс", "abductors": "отводящие", "adductors": "приводящие", "biceps": "бицепс",
            "calves": "икры", "chest": "грудь", "forearms": "предплечья", "glutes": "ягодицы",
            "hamstrings": "бицепс бедра", "lats": "широчайшие", "lower back": "поясница",
            "middle back": "середина спины", "neck": "шея", "quadriceps": "квадрицепс", "shoulders": "плечи",
            "traps": "трапеции", "triceps": "трицепс",
        ]
        return names[m.lowercased()] ?? m
    }

    /// "грудь, трицепс · штанга".
    nonisolated static func note(_ e: ExerciseItem) -> String {
        var parts: [String] = []
        let muscles = (e.primaryMuscles ?? []).map(muscle)
        if !muscles.isEmpty { parts.append(muscles.joined(separator: ", ")) }
        if let eq = e.equipment, !eq.isEmpty { parts.append(eq) }
        if e.source == "custom" { parts.append("свое") }
        return parts.joined(separator: " · ")
    }

    /// "3 × 8–10 · отдых 2:00".
    nonisolated static func target(_ i: RoutineDetail.Item) -> String {
        var parts: [String] = []
        let reps: String? = switch (i.targetRepsMin, i.targetRepsMax) {
        case let (a?, b?) where a != b: "\(a)–\(b)"
        case let (a?, _): "\(a)"
        case let (nil, b?): "\(b)"
        default: nil
        }
        if let s = i.targetSets { parts.append(reps.map { "\(s) × \($0)" } ?? Words.plural(s, "подход", "подхода", "подходов")) }
        else if let reps { parts.append("× " + reps) }
        if let r = i.restSeconds { parts.append(String(format: "отдых %d:%02d", r / 60, r % 60)) }
        return parts.joined(separator: " · ")
    }
}

extension ExerciseLibrary {
    nonisolated static let demoExercises: [ExerciseItem] = [
        .init(id: "x1", source: "library", name: "Barbell Squat", category: "strength", equipment: "barbell",
              primaryMuscles: ["quadriceps"], trackingMode: "weight_reps"),
        .init(id: "x2", source: "library", name: "Romanian Deadlift", category: "strength", equipment: "barbell",
              primaryMuscles: ["hamstrings"], trackingMode: "weight_reps"),
        .init(id: "x3", source: "library", name: "Pullups", category: "strength", equipment: "body only",
              primaryMuscles: ["lats"], trackingMode: "bodyweight_reps"),
        .init(id: "x4", source: "custom", name: "Планка", category: nil, equipment: nil, primaryMuscles: ["abdominals"],
              trackingMode: "duration"),
    ]

    nonisolated static let demoRoutine = RoutineDetail(id: "r1", name: "Ноги", weekday: 1, note: "", exercises: [
        .init(exerciseId: "x1", exerciseName: "Barbell Squat", targetSets: 4, targetRepsMin: 6, targetRepsMax: 8,
              restSeconds: 150, trackingMode: "weight_reps"),
        .init(exerciseId: "x2", exerciseName: "Romanian Deadlift", targetSets: 3, targetRepsMin: 10, targetRepsMax: 10,
              restSeconds: 120, trackingMode: "weight_reps"),
    ])
}
