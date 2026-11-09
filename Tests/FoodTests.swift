import Foundation
import Testing
@testable import LifeOS

/// A local moment of today at hh:mm, as the server writes logged_at.
private func at(_ h: Int, _ m: Int) -> String {
    let d = Day.calendar.date(bySettingHour: h, minute: m, second: 0, of: .now)!
    return ISO8601DateFormatter.string(from: d, timeZone: .current, formatOptions: .withInternetDateTime)
}

private let fixtureDay = Data("""
{"data": {
  "date": "2026-11-09",
  "totals": {"kcal": 820, "protein_g": 41, "fat_g": 30, "carbs_g": 90,
             "fiber_g": null, "sugar_g": null, "salt_g": null, "entries": 3},
  "meals": {
    "breakfast": [
      {"id": "e1", "date": "2026-11-09", "meal": "breakfast", "item_id": "i1", "name": "Омлет",
       "grams": 200, "kcal": 380, "protein_g": 24, "fat_g": 28, "carbs_g": 4, "fiber_g": null,
       "sugar_g": null, "salt_g": null, "estimated": false, "note": "", "position": 0,
       "logged_at": "\(at(8, 40))"},
      {"id": "e2", "date": "2026-11-09", "meal": "breakfast", "item_id": null, "name": "хлеб",
       "grams": null, "kcal": 140, "protein_g": 5, "fat_g": 1, "carbs_g": 27, "fiber_g": null,
       "sugar_g": null, "salt_g": null, "estimated": true, "note": "", "position": 1,
       "logged_at": "\(at(8, 45))"}
    ],
    "lunch": [
      {"id": "e3", "date": "2026-11-09", "meal": "lunch", "item_id": null, "name": "Плов",
       "grams": 300, "kcal": 300, "protein_g": 12, "fat_g": 1, "carbs_g": 59, "fiber_g": null,
       "sugar_g": null, "salt_g": null, "estimated": true, "note": "", "position": 0,
       "logged_at": "\(at(13, 15))"}
    ],
    "dinner": [],
    "snack": []
  },
  "active_kcal": null,
  "targets": {"kcal": 2000, "protein_g": 120, "fat_g": 70, "carbs_g": 220},
  "water_ml": 750
}}
""".utf8)

private let fixtureDayNoTargets = Data("""
{"data": {
  "date": "2026-11-09",
  "totals": {"kcal": 0, "protein_g": 0, "fat_g": 0, "carbs_g": 0,
             "fiber_g": null, "sugar_g": null, "salt_g": null, "entries": 0},
  "meals": {"breakfast": [], "lunch": [], "dinner": [], "snack": []},
  "active_kcal": null,
  "targets": null,
  "water_ml": 0
}}
""".utf8)

private let fixtureWater = Data("""
{"data": {"date": "2026-11-09", "ml": 1250, "goal_ml": 2000}}
""".utf8)

private let fixtureItems = Data("""
{"data": [
  {"id": "i1", "source": "custom", "off_code": null, "name": "Творог 5%", "brand": "Простоквашино",
   "per": "100g", "kcal": 121, "protein_g": 17, "fat_g": 5, "carbs_g": 1.8, "fiber_g": null,
   "sugar_g": null, "salt_g": null, "servings": [{"label": "пачка", "grams": 180}],
   "archived": false, "created_at": "2026-10-01T10:00:00Z", "updated_at": "2026-10-01T10:00:00Z"}
], "count": 1, "total": 1}
""".utf8)

@MainActor struct FoodTests {
    @Test func rowsFromDay() {
        let day = try! Wire.decode(FoodDay.self, from: fixtureDay)  // завтрак 2 записи в 08:40, обед 1 запись
        let rows = FoodModel.rows(day)
        #expect(rows.map(\.title) == ["Завтрак", "Обед", "Перекус", "Ужин"])
        #expect(rows.map(\.id) == ["breakfast", "lunch", "snack", "dinner"])
        #expect(rows[0].time == "8:40")
        #expect(rows[0].kcal == 520)
        #expect(rows[0].items == "Омлет, хлеб")
        #expect(rows[1].time == "13:15")
        #expect(rows[2].kcal == nil)
        #expect(rows[2].time == nil)
        #expect(rows[2].items == nil)
        #expect(day.meals.breakfast[0].grams == 200)
        #expect(day.meals.breakfast[0].itemId == "i1")
        #expect(day.meals.breakfast[1].itemId == nil)
    }

    @Test func rowsNameAtMostThree() {
        let e = """
        {"id": "x", "meal": "dinner", "item_id": null, "name": "N", "grams": null, "kcal": 10,
         "protein_g": 0, "logged_at": "2026-11-09T19:00:00Z"}
        """
        let five = (1...5).map { e.replacingOccurrences(of: "\"N\"", with: "\"П\($0)\"") }.joined(separator: ",")
        let json = """
        {"data": {"date": "2026-11-09",
          "totals": {"kcal": 50, "protein_g": 0, "fat_g": 0, "carbs_g": 0, "entries": 5},
          "meals": {"breakfast": [], "lunch": [], "snack": [], "dinner": [\(five)]},
          "targets": null}}
        """
        let day = try! Wire.decode(FoodDay.self, from: Data(json.utf8))
        #expect(FoodModel.rows(day)[3].items == "П1, П2, П3 и еще 2")
        #expect(FoodModel.rows(day)[3].kcal == 50)
    }

    @Test func noTargets() {   // Review Focus 1
        let day = try! Wire.decode(FoodDay.self, from: fixtureDayNoTargets)
        #expect(day.targets == nil)
    }

    @Test func waterAndItems() {
        let w = try! Wire.decode(FoodWater.self, from: fixtureWater)
        #expect(w.ml == 1250)
        #expect(w.goalMl == 2000)
        let items = try! Wire.decode([FoodItem].self, from: fixtureItems)
        #expect(items.count == 1)
        #expect(items[0].proteinG == 17)
        #expect(items[0].per == "100g")
        #expect(items[0].servings.first?.grams == 180)
        #expect(items[0].servings.first?.label == "пачка")
    }

    @Test func mealByHour() {
        #expect(FoodModel.meal(at: 8).title == "Завтрак")
        #expect(FoodModel.meal(at: 14).key == "lunch")
        #expect(FoodModel.meal(at: 17).title == "Перекус")
        #expect(FoodModel.meal(at: 22).key == "dinner")
        #expect(FoodModel.meal(at: 4).key == "dinner")
        #expect(FoodModel.meal(at: 5).key == "breakfast")
        #expect(FoodModel.meal(at: 10).key == "breakfast")
        #expect(FoodModel.meal(at: 11).key == "lunch")
        #expect(FoodModel.meal(at: 16).key == "snack")
        #expect(FoodModel.meal(at: 18).key == "dinner")
    }

    @Test func waterEffectOverlay() {
        var s = FoodModel.Snapshot.demo
        FoodModel.apply([.water(date: "2026-11-09", ml: 250)], to: &s, date: "2026-11-09")
        #expect(s.waterMl == 1500)   // demo: 1250 + 250
        FoodModel.apply([.water(date: "2026-11-08", ml: 250)], to: &s, date: "2026-11-09")
        #expect(s.waterMl == 1500)   // другой день не считается
    }

    @Test func entryEffectOverlay() {
        var s = FoodModel.Snapshot.demo
        FoodModel.apply([.foodEntry(date: "2026-11-09", meal: "snack", name: "Банан", kcal: 90, proteinG: 1)], to: &s, date: "2026-11-09")
        #expect(s.kcal == 1330)
        #expect(s.protein == 59)
        #expect(s.meals[2].kcal == 90)
        #expect(s.meals[2].items == "Банан")
        #expect(s.entries == FoodModel.Snapshot.demo.entries + 1)
        FoodModel.apply([.foodEntry(date: "2026-11-08", meal: "snack", name: "Банан", kcal: 90, proteinG: 1)], to: &s, date: "2026-11-09")
        #expect(s.kcal == 1330)
    }

    @Test func demoSnapshot() {
        let s = FoodModel.Snapshot.demo
        #expect(s.kcal == 1240 && s.kcalTarget == 2000)
        #expect(s.protein == 58 && s.proteinTarget == 120)
        #expect(s.fat == 44 && s.fatTarget == 70)
        #expect(s.carbs == 142 && s.carbsTarget == 220)
        #expect(s.waterMl == 1250 && s.waterGoalMl == 2000)
        #expect(s.meals.count == 4)
        #expect(s.frequent.map(\.name) == ["Капучино", "Творог 5%", "Банан", "Курица гриль", "Гречка", "Яблоко"])
        #expect(!s.empty)
    }

    @Test func barcodeValidation() {
        #expect(FoodModel.validCode("4870001234567"))
        #expect(!FoodModel.validCode("48-70"))
        #expect(!FoodModel.validCode(""))
        #expect(!FoodModel.validCode(String(repeating: "1", count: 21)))
    }
}
