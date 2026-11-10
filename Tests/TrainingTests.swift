import Foundation
import Testing
@testable import LifeOS

@MainActor struct TrainingTests {
    @Test func exercisesAndRoutineDecode() throws {
        let list = try Wire.decode([ExerciseItem].self, from: Data("""
        {"data": [{"id": "e", "source": "library", "name": "Barbell Squat", "category": "strength",
          "equipment": "barbell", "level": "intermediate", "force": "push", "mechanic": "compound",
          "primary_muscles": ["quadriceps"], "secondary_muscles": ["glutes"], "instructions": [], "images": [],
          "tracking_mode": "weight_reps", "archived": false}], "count": 1, "total": 1}
        """.utf8))
        #expect(ExerciseLibrary.note(list[0]) == "квадрицепс · barbell")
        let r = try Wire.decode(RoutineDetail.self, from: Data("""
        {"data": {"id": "r", "name": "Ноги", "weekday": 1, "position": 0, "note": null, "exercises": [
          {"id": "re", "exercise_id": "e", "position": 1, "target_sets": 4, "target_reps_min": 6,
           "target_reps_max": 8, "target_duration_seconds": null, "rest_seconds": 150, "note": null,
           "exercise_name": "Barbell Squat", "tracking_mode": "weight_reps", "images": [],
           "primary_muscles": ["quadriceps"]}]}}
        """.utf8))
        #expect(r.exercises.first?.targetSets == 4)
        #expect(ExerciseLibrary.target(r.exercises[0]) == "4 × 6–8 · отдых 2:30")
    }

    @Test func words() {
        var i = ExerciseLibrary.demoRoutine.exercises[1]
        #expect(ExerciseLibrary.target(i) == "3 × 10 · отдых 2:00")
        i.targetSets = nil
        i.restSeconds = nil
        #expect(ExerciseLibrary.target(i) == "× 10")
        #expect(ExerciseLibrary.muscle("Lower Back") == "поясница")
        #expect(ExerciseLibrary.muscle("other") == "other")
        #expect(ExerciseLibrary.modeTitle("duration") == "Время")
    }

    @Test func demoAddAndRemove() async throws {
        let m = WorkoutModel(demo: true)
        let before = m.exercises.count
        try await m.add(exercise: ExerciseLibrary.demoExercises[2])
        #expect(m.exercises.count == before + 1)
        #expect(m.current == "demo-x3")
        await m.remove(exercise: "demo-x3")
        #expect(m.exercises.count == before)
    }
}
