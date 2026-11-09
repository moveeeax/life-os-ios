import Foundation
import Testing
@testable import LifeOS

// A leg day as GET workout/sessions/active gives it
// (life-os-cpp/docs/openapi.yaml, schema WorkoutSession): the squat with two
// sets done out of four, last time 80 × 8 three times.

private func set(_ id: String, _ position: Int, _ kg: Double, _ reps: Int) -> String {
    """
    {"id": "\(id)", "position": \(position), "kind": "work", "weight_kg": \(kg), "reps": \(reps),
     "duration_seconds": null, "distance_m": null, "rpe": null, "completed_at": "2026-11-09T13:40:00Z"}
    """
}

private func previous(_ position: Int, _ kg: Double, _ reps: Int) -> String {
    """
    {"position": \(position), "kind": "work", "weight_kg": \(kg), "reps": \(reps),
     "duration_seconds": null, "distance_m": null, "rpe": null}
    """
}

private func session(_ sets: [String]) -> WorkoutSession {
    let json = """
    {"data": {"id": "s1", "routine_id": "legs", "name": "Ноги", "started_at": "2026-11-09T13:34:00Z",
     "finished_at": null, "note": "", "bodyweight_kg": 81.4, "health_status": null, "hr_avg": null,
     "hr_max": null, "hr_samples": 0, "band_workout_id": null, "band_calories_kcal": null,
     "reconciled_at": null,
     "exercises": [
      {"id": "ex1", "exercise_id": "squat", "position": 1, "target_sets": 4, "target_reps_min": 6,
       "target_reps_max": 8, "target_duration_seconds": null, "rest_seconds": 120, "note": "",
       "exercise_name": "Присед со штангой", "tracking_mode": "weight_reps", "images": [],
       "primary_muscles": ["quads"],
       "sets": [\(sets.joined(separator: ","))],
       "previous_sets": [\(previous(1, 80, 8)), \(previous(2, 80, 8)), \(previous(3, 80, 8))]},
      {"id": "ex2", "exercise_id": "rdl", "position": 2, "target_sets": null, "target_reps_min": 10,
       "target_reps_max": 12, "target_duration_seconds": null, "rest_seconds": 90, "note": "",
       "exercise_name": "Румынская тяга", "tracking_mode": "weight_reps", "images": [],
       "primary_muscles": [], "sets": [], "previous_sets": []}
     ]}}
    """
    return try! Wire.decode(WorkoutSession.self, from: Data(json.utf8))
}

private let sessionFixture = session([set("set-1", 1, 60, 10), set("set-2", 2, 80, 8)])
private let sessionWithSet3 = session([set("set-1", 1, 60, 10), set("set-2", 2, 80, 8), set("set-3", 3, 80, 8)])

private func p(_ kg: Double, _ reps: Int) -> WorkoutSession.PreviousSet {
    .init(position: 0, weightKg: kg, reps: reps)
}

@MainActor struct WorkoutTests {
    @Test func lastWords() {
        #expect(WorkoutModel.last([p(80, 8), p(80, 8), p(80, 7)]) == "прошлый: 80 × 8, 80 × 8, 80 × 7")
        #expect(WorkoutModel.last([p(70, 10), p(70, 10), p(70, 10)]) == "прошлый: 70 × 10 × 3")
        #expect(WorkoutModel.last([]) == "первый раз")
    }

    @Test func decodesTheSession() {
        let e = sessionFixture.exercises[0]
        #expect(e.exerciseName == "Присед со штангой")
        #expect(e.targetSets == 4 && e.restSeconds == 120)
        #expect(e.sets.map(\.id) == ["set-1", "set-2"])
        #expect(e.previousSets.count == 3)
        #expect(sessionFixture.finishedAt == nil)
    }

    @Test func rowsFillFromPrevious() {
        let rows = WorkoutModel.rows(sessionFixture, effects: [])
        #expect(rows[0].sets.count == 4)
        #expect(rows[0].sets[2].done == false)
        #expect(rows[0].sets[2].weightKg == 80)
        #expect(rows[0].next?.id == rows[0].sets[2].id)
        #expect(rows[0].last == "прошлый: 80 × 8 × 3")
    }

    @Test func rowsWithoutPreviousTakeTheTarget() {
        let rows = WorkoutModel.rows(sessionFixture, effects: [])
        #expect(rows[1].sets.count == 1)
        #expect(rows[1].next?.reps == 10)
        #expect(rows[1].next?.weightKg == nil)
        #expect(rows[1].last == "первый раз")
    }

    @Test func pendingSetNotDuplicated() {
        let e = Effect.set(sessionExerciseId: "ex1", setId: "set-3", position: 3, weightKg: 80, reps: 8)
        let rows = WorkoutModel.rows(sessionWithSet3, effects: [e])
        #expect(rows[0].sets.filter(\.done).count == 3)
    }

    @Test func pendingSetShown() {
        let e = Effect.set(sessionExerciseId: "ex1", setId: "new", position: 3, weightKg: 80, reps: 8)
        let rows = WorkoutModel.rows(sessionFixture, effects: [e])
        #expect(rows[0].sets[2].done)
        #expect(rows[0].sets[2].id == "new")
        #expect(rows[0].sets.count == 4)
    }

    @Test func sameEffectTwiceShownOnce() {
        let e = Effect.set(sessionExerciseId: "ex1", setId: "new", position: 3, weightKg: 80, reps: 8)
        let rows = WorkoutModel.rows(sessionFixture, effects: [e, e])
        #expect(rows[0].sets.filter(\.done).count == 3)
    }

    @Test func demoIsTheDesign() {
        let m = WorkoutModel(demo: true)
        #expect(m.exercises.map(\.title) == ["Присед со штангой", "Румынская тяга", "Выпады"])
        #expect(m.exercises[0].sets.filter(\.done).count == 2)
        #expect(m.header.name == "Ноги" && m.header.note == "18:34 · 23 мин")
        #expect(m.restLeft == 74 && m.restTotal == 120)
        #expect(m.current == m.exercises[0].id)
        #expect(m.readiness?.score == 72)
    }
}
