import Foundation

/// The API's answers as the screens read them, after
/// `life-os-cpp/docs/openapi.yaml` (site commit 96fa6e1). Keys are snake_case
/// on the wire and camelCase here; only the fields a screen uses are decoded.
enum Wire {
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Envelope<T>.self, from: data).data
    }

    private struct Envelope<T: Decodable>: Decodable { let data: T }
}

// MARK: GET today (schema Today)

/// The day's digest. A section is absent when its module is off, the user has
/// nothing there, or it failed.
struct TodayDigest: Decodable, Sendable {
    struct Money: Decodable, Sendable {
        struct Currency: Decodable, Sendable {
            let currency: String
            /// Spent on the date in this currency.
            let today: Double
            /// Median spend of the three months before.
            let median3: Double?
        }
        let currencies: [Currency]
    }

    struct Health: Decodable, Sendable {
        let restingBpm: Int?
        let sleepMinutes: Int?
        let steps: Int?
    }

    struct Habits: Decodable, Sendable {
        let done: Int
        let total: Int
    }

    struct Tasks: Decodable, Sendable {
        let lateCount: Int
        let inboxCount: Int
    }

    let money: Money?
    let health: Health?
    let habits: Habits?
    let tasks: Tasks?
    let errors: [String]
}

// MARK: GET food/day (schema FoodDay)

struct FoodDay: Decodable, Sendable {
    struct Totals: Decodable, Sendable {
        let kcal: Double
        let proteinG: Double
        let fatG: Double
        let carbsG: Double
        let entries: Int
    }

    struct Entry: Decodable, Sendable, Identifiable {
        let id: String
        let meal: String
        let name: String
        let kcal: Double
        let proteinG: Double
        let loggedAt: String
    }

    struct Meals: Decodable, Sendable {
        let breakfast: [Entry]
        let lunch: [Entry]
        let dinner: [Entry]
        let snack: [Entry]

        var all: [Entry] { breakfast + lunch + snack + dinner }
    }

    /// Null until the profile is complete.
    struct Targets: Decodable, Sendable {
        let kcal: Int
        let proteinG: Int
        let fatG: Int
        let carbsG: Int
    }

    let date: String
    let totals: Totals
    let meals: Meals
    let targets: Targets?
    let waterMl: Int?
}

// MARK: GET now/day (schema NowDay)

struct NowDay: Decodable, Sendable {
    struct Event: Decodable, Sendable, Identifiable {
        let id: String
        let title: String
        /// RFC 3339 in UTC, or YYYY-MM-DD for an all-day event.
        let start: String
        let end: String
        let allDay: Bool
    }

    struct Focus: Decodable, Sendable {
        let start: String?
        let end: String?
        let label: String?
    }

    struct Workout: Decodable, Sendable {
        let start: String?
        /// Null while it runs.
        let end: String?
        let name: String?
    }

    struct Task: Decodable, Sendable {
        let id: String?
        let title: String?
        /// HH:MM local.
        let time: String?
        let status: String?
    }

    let date: String
    /// ok, off, not_linked, disconnected, unavailable: why events may be empty.
    let calendar: String
    let events: [Event]
    let focus: [Focus]
    let workouts: [Workout]
    let tasks: [Task]
}

// MARK: GET tasks/agenda (schema TaskAgenda)

struct TaskAgenda: Decodable, Sendable {
    struct Task: Decodable, Sendable, Identifiable {
        let id: String
        let title: String
        let due: String?
        /// HH:MM in the person's zone, with a due day only.
        let dueTime: String?
        let status: String
    }

    let date: String
    let late: [Task]
    let soon: [Task]
}

// MARK: GET habits/days (schema HabitDays)

struct HabitDays: Decodable, Sendable, Identifiable {
    struct Day: Decodable, Sendable {
        let date: String
        let done: Bool
        /// Ticked by hand.
        let manual: Bool
        let value: Double?
    }

    let id: String
    let name: String
    /// daily or weekly.
    let schedule: String
    let perWeek: Int?
    let unit: String
    /// manual, or the catalog id of the series that ticks the day itself.
    let source: String
    /// Manual only: the amount a day must reach to count as done.
    let target: Double?
    let days: [Day]
    let weekDone: Int?
    let noData: Bool
}

// MARK: GET now/weather (schema NowWeather, or null without a city)

struct NowWeather: Decodable, Sendable {
    let place: String
    let temperature: Double
    /// WMO weather code.
    let code: Int
}
