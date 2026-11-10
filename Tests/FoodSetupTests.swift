import Foundation
import Testing
@testable import LifeOS

@MainActor struct FoodSetupTests {
    @Test func goalsDecodeWithAndWithoutComputation() throws {
        let full = try Wire.decode(FoodGoals.self, from: Data("""
        {"data": {"profile": {"height_cm": 181, "birth_date": "1990-05-14", "sex": "male", "activity": "light",
          "target_weight_kg": 78, "pace_kg_per_week": -0.4, "manual_weight_kg": null, "profile_note": "",
          "kcal_override": null, "protein_override_g": 120, "fat_override_g": null, "carbs_override_g": null,
          "updated_at": "x"},
          "weight": {"kg": 81.5, "source": "scale"}, "missing": [],
          "computed": {"age_years": 36, "bmr": 1790, "maintenance": 2460, "deficit": 440, "kcal": 2010,
                       "floored": false, "below_bmr": false, "protein_g": 147, "fat_g": 67, "carbs_g": 210},
          "targets": {"kcal": 2010, "protein_g": 120, "fat_g": 67, "carbs_g": 237}, "llm_available": true}}
        """.utf8))
        #expect(full.targets?.proteinG == 120)
        #expect(FoodSetup.line(full.targets!) == "2\u{202F}010 ккал · белок 120 г · жиры 67 г · углеводы 237 г"
                || FoodSetup.line(full.targets!) == "2 010 ккал · белок 120 г · жиры 67 г · углеводы 237 г")

        let empty = try Wire.decode(FoodGoals.self, from: Data("""
        {"data": {"profile": {"height_cm": null, "birth_date": null, "sex": null, "activity": "light",
          "target_weight_kg": null, "pace_kg_per_week": 0, "manual_weight_kg": null, "profile_note": "",
          "kcal_override": null, "protein_override_g": null, "fat_override_g": null, "carbs_override_g": null,
          "updated_at": null},
          "weight": {"kg": null, "source": "none"}, "missing": ["height_cm", "birth_date", "sex",
          "target_weight_kg", "weight"], "computed": null, "targets": null, "llm_available": false}}
        """.utf8))
        #expect(empty.targets == nil)
        #expect(empty.missing.map(FoodSetup.missingTitle).last == "текущий вес")
    }

    @Test func words() {
        #expect(FoodSetup.number("82,5") == 82.5)
        #expect(FoodSetup.number("") == nil)
        #expect(FoodSetup.activityTitle("very_active") == "Очень высокая")
    }
}
