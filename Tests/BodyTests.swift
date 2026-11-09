import Foundation
import Testing
@testable import LifeOS

// The body of 9 November 2026 as GET fitness/measurements, fitness/body,
// fitness/summary, fitness/sleep, workout/routines, workout/sessions and
// workout/sessions/active give it (life-os-cpp/docs/openapi.yaml).

private func tape(_ id: String, _ date: String, waist: String = "null", chest: String = "null",
                  neck: String = "null") -> String {
    """
    {"id": "\(id)", "date": "\(date)", "waist_cm": \(waist), "chest_cm": \(chest), "hips_cm": null,
     "neck_cm": \(neck), "arm_cm": null, "thigh_cm": null, "note": "",
     "created_at": "\(date)T08:00:00Z", "updated_at": "\(date)T08:00:00Z"}
    """
}

/// Newest first, as the server orders them: the waist 84.0 on 28 October and
/// 85.5 on 12 October; the chest once; the neck only on 12 October.
private let fixtureMeasures = Data("""
{"data": [
  \(tape("m2", "2026-10-28", waist: "84.0", chest: "102.0")),
  \(tape("m1", "2026-10-12", waist: "85.5", neck: "39.0"))
], "total": 2}
""".utf8)

private let fixtureBody = Data("""
{"data": [
  {"timestamp": "2026-11-01T07:10:00Z", "weight_kg": 82.6, "bmi": null, "body_fat_pct": null,
   "muscle_mass_kg": null, "water_pct": null, "bone_mass_kg": null, "visceral_fat_score": null,
   "basal_metabolism_kcal": null, "metabolic_age": null},
  {"timestamp": "2026-11-02T07:05:00Z", "weight_kg": 82.4, "bmi": 24.1, "body_fat_pct": 18.2,
   "muscle_mass_kg": 63.0, "water_pct": 55.0, "bone_mass_kg": 3.2, "visceral_fat_score": 8,
   "basal_metabolism_kcal": 1780, "metabolic_age": 33},
  {"timestamp": "2026-11-09T07:00:00Z", "weight_kg": 81.4, "bmi": null, "body_fat_pct": null,
   "muscle_mass_kg": null, "water_pct": null, "bone_mass_kg": null, "visceral_fat_score": null,
   "basal_metabolism_kcal": null, "metabolic_age": null}
], "count": 3, "total": 3}
""".utf8)

private let fixtureSleep = Data("""
{"data": [
  {"sleep_id": "s1", "start_at": "2026-11-08T22:40:00Z", "end_at": "2026-11-09T05:52:00Z",
   "duration_minutes": 432, "time_asleep_minutes": 410, "time_awake_minutes": 22, "sleep_score": 81,
   "sleep_score_source": "band", "is_nap": false, "timezone": "Asia/Almaty",
   "stages": [{"stage": "light", "minutes": 230}, {"stage": "deep", "minutes": 98},
              {"stage": "rem", "minutes": 82}, {"stage": "awake", "minutes": 22}]},
  {"sleep_id": "s2", "start_at": "2026-11-09T09:00:00Z", "end_at": "2026-11-09T09:30:00Z",
   "duration_minutes": 30, "time_asleep_minutes": 30, "time_awake_minutes": 0, "sleep_score": null,
   "sleep_score_source": null, "is_nap": true, "timezone": "Asia/Almaty", "stages": []}
], "count": 2, "total": 2}
""".utf8)

private let fixtureRoutines = Data("""
{"data": [
  {"id": "r-legs", "name": "Ноги", "weekday": 1, "position": 0, "note": "", "exercise_count": 3},
  {"id": "r-back", "name": "Спина и бицепс", "weekday": 3, "position": 1, "note": "", "exercise_count": 5},
  {"id": "r-free", "name": "Растяжка", "weekday": null, "position": 2, "note": "", "exercise_count": 4}
], "count": 3, "total": 3}
""".utf8)

private let fixtureSessions = Data("""
{"data": [
  {"id": "w2", "name": "Спина и бицепс", "routine_id": "r-back", "started_at": "2026-11-04T13:00:00Z",
   "finished_at": "2026-11-04T13:52:00Z", "health_status": "matched", "hr_avg": 120, "hr_max": 160,
   "band_calories_kcal": 380, "exercise_count": 5, "set_count": 15, "volume_kg": 5200},
  {"id": "w1", "name": "Ноги", "routine_id": "r-legs", "started_at": "2026-11-02T13:00:00Z",
   "finished_at": "2026-11-02T13:55:00Z", "health_status": null, "hr_avg": null, "hr_max": null,
   "band_calories_kcal": null, "exercise_count": 3, "set_count": 10, "volume_kg": 6400}
], "count": 2, "total": 2}
""".utf8)

@MainActor struct BodyTests {
    @Test func readinessScore() {
        let r = WorkoutReadiness(sleepMinutes: 432, sleepMinutesAvg30d: 450, restingBpm: 58, restingBpmAvg30d: 59)
        let x = BodyModel.readiness(r)
        #expect(x.score == 98)          // 60×432/450 = 57.6, плюс пульс 40, округление 98
        #expect(x.words == "можно по плану")
        #expect(x.caption == "сон 7 ч 12 · пульс 58, обычный")
    }

    @Test func readinessFromTheWire() throws {
        let r = try Wire.decode(WorkoutReadiness.self, from: Data("""
        {"data": {"sleep_minutes": 432, "sleep_score": 81, "sleep_minutes_avg_30d": 450, "resting_bpm": 58,
                  "resting_bpm_avg_30d": 59, "stress": 30, "stress_avg_30d": 28, "bodyweight_kg": 81.4}}
        """.utf8))
        #expect(r.sleepMinutesAvg30d == 450)
        #expect(r.restingBpmAvg30d == 59)
        #expect(BodyModel.readiness(r).score == 98)
    }

    @Test func readinessWithoutPulse() {
        let x = BodyModel.readiness(WorkoutReadiness(sleepMinutes: 300, sleepMinutesAvg30d: nil, restingBpm: nil,
                                                     restingBpmAvg30d: nil))
        #expect(x.score == nil)
        #expect(x.words == "мало данных")
    }

    @Test func readinessHighPulse() {
        // Sleep 60 × 300/450 = 40; pulse 40 − 4 × (66 − 59) = 12; 52, "полегче".
        let x = BodyModel.readiness(WorkoutReadiness(sleepMinutes: 300, sleepMinutesAvg30d: 450, restingBpm: 66,
                                                     restingBpmAvg30d: 59))
        #expect(x.score == 52)
        #expect(x.words == "полегче")
        #expect(x.caption == "сон 5 ч 00 · пульс 66, выше обычного")
    }

    @Test func measuresWithDelta() {
        let m = BodyModel.measures(try! Wire.decode([TapeMeasurement].self, from: fixtureMeasures))
        #expect(m.first?.title == "Талия")
        #expect(m.first?.value == "84,0 см")
        #expect(m.first?.note == "28 окт. · −1,5")
        #expect(m.map(\.id) == ["waist_cm", "chest_cm", "neck_cm"])
        #expect(m[1].note == "28 окт.")
        #expect(m[2].note == "12 окт.")
    }

    @Test func bandEmptyKeepsMeasures() {   // Review Focus 3
        var s = BodyModel.Snapshot.demo
        s.sleep7 = Array(repeating: 0, count: 7); s.steps7 = s.sleep7
        #expect(s.bandEmpty)
        #expect(!s.measures.isEmpty)
    }

    @Test func weekdayIndexMonday() {
        #expect(BodyModel.weekdayIndex(Day.moment("2026-11-09T12:00:00Z")!) == 0)
    }

    @Test func weightDeltaAgainstAWeekAgo() {
        let rows = try! Wire.decode([FitnessBody].self, from: fixtureBody)
        let d = BodyModel.weightDelta(rows, now: Day.moment("2026-11-09T12:00:00Z")!)
        #expect(d.map { ($0 * 10).rounded() / 10 } == -1.0)   // 81.4 − 82.4 (2 Nov is nearest to 2 Nov 12:00)
        #expect(BodyModel.weightDelta(Array(rows.suffix(1)), now: .now) == nil)
    }

    @Test func lastNightAndDeepSleep() {
        let rows = try! Wire.decode([FitnessSleep].self, from: fixtureSleep)
        let night = BodyModel.night(rows)
        #expect(night?.durationMinutes == 432)
        #expect(night.flatMap(BodyModel.deep) == 98)
    }

    @Test func activeSessionNull() throws {
        let none = try Wire.decode(WorkoutActive?.self, from: Data(#"{"data": null}"#.utf8))
        #expect(none == nil)
        let some = try Wire.decode(WorkoutActive?.self, from: Data(#"{"data": {"id": "w9", "name": "Ноги"}}"#.utf8))
        #expect(some?.id == "w9")
    }

    @Test func weekOfWorkouts() {
        let routines = try! Wire.decode([WorkoutRoutine].self, from: fixtureRoutines)
        let sessions = try! Wire.decode([WorkoutSessionSummary].self, from: fixtureSessions)
        let now = Day.moment("2026-11-04T15:00:00Z")!   // a Wednesday
        let s = BodyModel.snapshot(summary: [], sleep: [], body: [], tape: [], routines: routines,
                                   sessions: sessions, active: "w9", readiness: nil, now: now)
        #expect(s.weekPlan == [true, false, true, false, false, false, false])
        #expect(s.weekDone == [true, false, true, false, false, false, false])
        #expect(s.today == 2)
        #expect(s.todayRoutine?.name == "Спина и бицепс")
        #expect(s.todayRoutine?.exercises == "5 упражнений")
        #expect(s.todayRoutine?.minutes == 52)
        #expect(s.activeSessionId == "w9")
        #expect(s.routines.map(\.day) == ["Пн", "Ср", ""])
        #expect(s.routines[0].note == "был 2 нояб. · 55 мин")
        #expect(s.routines[1].note == "был сегодня · 52 мин")
        #expect(s.routines[2].note == "без дня")
        #expect(s.bandEmpty)
    }

    @Test func queuedTapeIsShown() {
        let served = try! Wire.decode([TapeMeasurement].self, from: fixtureMeasures)
        let today = Day.string()
        let tape = BodyModel.withQueued(served, effects: [
            .water(date: today, ml: 250),
            .measurement(date: today, values: ["waist_cm": 81.5, "neck_cm": 37]),
        ])
        let m = BodyModel.measures(tape)
        #expect(m.first { $0.id == "waist_cm" }?.value == Num.dec(81.5, 1) + " см")
        #expect(m.first { $0.id == "waist_cm" }?.note.hasPrefix("сегодня") == true)
        #expect(m.first { $0.id == "neck_cm" }?.value == Num.dec(37, 1) + " см")
        #expect(BodyModel.withQueued(served, effects: []).count == served.count)
    }
}
