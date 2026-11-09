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
