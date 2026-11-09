import Foundation

// The food section's answers (life-os-cpp/docs/openapi.yaml, tag food).

// MARK: GET food/day (schema FoodDay)

struct FoodDay: Decodable, Sendable {
    struct Totals: Decodable, Sendable {
        let kcal: Double
        let proteinG: Double
        let fatG: Double
        let carbsG: Double
        let entries: Int
    }

    /// Schema FoodEntry.
    struct Entry: Decodable, Sendable, Identifiable {
        let id: String
        /// breakfast, lunch, dinner or snack.
        let meal: String
        let name: String
        /// Null for a quick entry without weight.
        let grams: Double?
        /// The product it came from; null for a quick entry or an estimate.
        let itemId: String?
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

// MARK: GET food/week (schema FoodWeek)

/// Seven days of totals from a Monday, against the daily targets.
struct FoodWeek: Decodable, Sendable {
    struct Day: Decodable, Sendable {
        let date: String
        let kcal: Double
        let proteinG: Double
        let fatG: Double
        let carbsG: Double
        let entries: Int
    }

    let from: String
    let days: [Day]
    /// Null until the profile is complete.
    let targets: FoodDay.Targets?
}

// MARK: GET food/water (schema FoodWater)

struct FoodWater: Decodable, Sendable {
    let date: String
    let ml: Int
    /// 2000 until the person sets one.
    let goalMl: Int
}

// MARK: GET food/items, GET food/recent (schema FoodItem)

/// One of the person's products. The lists come as `{data, count, total}`;
/// `Link.get` takes `data` and the counts are not needed.
struct FoodItem: Decodable, Sendable, Identifiable, Equatable {
    struct Serving: Decodable, Sendable, Equatable {
        let label: String
        let grams: Double
    }

    let id: String
    let name: String
    let brand: String
    /// 100g or 100ml: what the numbers below are for.
    let per: String
    let kcal: Double
    let proteinG: Double
    let fatG: Double
    let carbsG: Double
    let servings: [Serving]
}
