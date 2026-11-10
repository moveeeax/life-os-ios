import Foundation

// The body's answers (life-os-cpp/docs/openapi.yaml, tags fitness and
// workout). The fitness lists come as `{data, count, total}` and the tape
// measurements as `{data, total}`; `Link.get` takes `data`.

// MARK: GET fitness/summary (SummaryListResponse)

/// One local day of the band.
struct FitnessSummary: Decodable, Sendable {
    /// YYYY-MM-DD.
    let date: String
    let steps: Int
    let sleepDurationMinutes: Int?
    let restingBpm: Int?
}

// MARK: GET fitness/sleep (SleepListResponse)

/// One sleep session, time-ordered in the list.
struct FitnessSleep: Decodable, Sendable {
    struct Stage: Decodable, Sendable {
        /// deep, light, rem or awake.
        let stage: String
        let minutes: Int
    }

    let startAt: String
    let endAt: String
    let durationMinutes: Int
    let isNap: Bool
    let stages: [Stage]
}

// MARK: GET fitness/body (BodyListResponse)

/// A weighing from the scales, time-ordered in the list.
struct FitnessBody: Decodable, Sendable {
    let timestamp: String
    let weightKg: Double
}

// MARK: GET fitness/measurements (schema TapeMeasurement)

/// Girths measured by hand on a day, in cm; a girth not measured is null.
/// The list is newest first.
struct TapeMeasurement: Decodable, Sendable, Identifiable {
    let id: String
    /// YYYY-MM-DD.
    let date: String
    let waistCm: Double?
    let chestCm: Double?
    let hipsCm: Double?
    let neckCm: Double?
    let armCm: Double?
    let thighCm: Double?
}

// MARK: GET workout/routines (schema RoutineSummary)

struct WorkoutRoutine: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    /// 1 = Monday … 7 = Sunday; null for a routine on no day.
    let weekday: Int?
    let exerciseCount: Int
}

// MARK: GET workout/sessions (schema WorkoutSessionSummary)

/// A finished session, newest first in the list.
struct WorkoutSessionSummary: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let routineId: String?
    let startedAt: String
    let finishedAt: String
}

// MARK: GET workout/sessions/active (WorkoutActiveSessionResponse)

/// The unfinished session; the answer's `data` is null without one, so it is
/// fetched as `WorkoutActive?`. Only its id is read here.
struct WorkoutActive: Decodable, Sendable, Equatable {
    let id: String
}

// MARK: GET workout/readiness (WorkoutReadinessResponse)

/// The raw numbers; the score is the client's (BodyModel.readiness).
struct WorkoutReadiness: Decodable, Sendable {
    /// The longest non-nap sleep that ended in the last 18 hours.
    let sleepMinutes: Int?
    let sleepMinutesAvg30d: Int?
    /// The latest resting sample of the last 24 hours.
    let restingBpm: Int?
    let restingBpmAvg30d: Int?

    /// `convertFromSnakeCase` turns "avg_30d" into "Avg30D".
    enum CodingKeys: String, CodingKey {
        case sleepMinutes, restingBpm
        case sleepMinutesAvg30d = "sleepMinutesAvg30D"
        case restingBpmAvg30d = "restingBpmAvg30D"
    }
}

// MARK: POST workout/sessions, GET workout/sessions/{id} and
// GET workout/sessions/active (schema WorkoutSession)

/// A session with its exercises, their sets and the sets of the latest
/// earlier session that logged each exercise.
struct WorkoutSession: Decodable, Sendable, Identifiable, Equatable {
    struct Exercise: Decodable, Sendable, Identifiable, Equatable {
        /// The session exercise: the sets are written against it.
        let id: String
        let exerciseId: String
        let exerciseName: String
        let position: Int
        let targetSets: Int?
        let targetRepsMin: Int?
        let targetRepsMax: Int?
        let restSeconds: Int?
        let sets: [Set]
        let previousSets: [PreviousSet]
    }

    struct Set: Decodable, Sendable, Identifiable, Equatable {
        let id: String
        /// From 1.
        let position: Int
        /// work or warmup.
        let kind: String
        let weightKg: Double?
        let reps: Int?
    }

    struct PreviousSet: Decodable, Sendable, Equatable {
        let position: Int
        let weightKg: Double?
        let reps: Int?
    }

    let id: String
    let name: String
    let startedAt: String
    let finishedAt: String?
    let exercises: [Exercise]
}

// MARK: GET fitness/goals (schema FitnessGoals)

/// The person's daily steps goal: `steps` in effect (8000 while unset),
/// `stepsSet` false while it is the default.
struct FitnessGoals: Decodable, Sendable, Equatable {
    let steps: Int
    let stepsSet: Bool
}
