import Observation
import SwiftUI

// MARK: Wire (life-os-cpp src/api/FoodController.cpp, repositories/food/GoalsBody.hpp)

/// GET food/goals: the profile the targets are computed from, the weight
/// used, what is missing for the computation, and the targets in force.
struct FoodGoals: Decodable, Sendable, Equatable {
    struct Profile: Decodable, Sendable, Equatable {
        var heightCm: Int?
        var birthDate: String?
        /// male or female.
        var sex: String?
        /// sedentary, light, moderate, active or very_active.
        var activity: String
        var targetWeightKg: Double?
        var paceKgPerWeek: Double
        var manualWeightKg: Double?
        var kcalOverride: Int?
        var proteinOverrideG: Int?
        var fatOverrideG: Int?
        var carbsOverrideG: Int?
    }
    struct Weight: Decodable, Sendable, Equatable {
        let kg: Double?
        /// scale, manual or none.
        let source: String
    }
    struct Macros: Decodable, Sendable, Equatable {
        let kcal: Double
        let proteinG: Double
        let fatG: Double
        let carbsG: Double
    }

    var profile: Profile
    let weight: Weight
    let missing: [String]
    let computed: Macros?
    let targets: Macros?
}

// MARK: Model

/// Food's setup: the goals and the person's own products.
///
/// Sources: GET food/goals. Online at once: PUT food/goals (the fields
/// sent), PUT food/water/goal {ml}, POST food/items, PATCH and DELETE
/// food/items/{id}; Food reloads past its cache after.
@MainActor
@Observable
final class FoodSetup {
    private(set) var goals: FoodGoals?
    private(set) var busy = false
    private(set) var problem: String?
    private let demo: Bool

    init(demo: Bool) {
        self.demo = demo
        if demo { goals = Self.demoGoals }
    }

    func loadGoals() async {
        guard !demo else { return }
        problem = nil
        do { goals = try await ask("GET", "food/goals", nil, query: ["tz": Day.zone]) } catch {
            problem = SettingsModel.say(error)
        }
    }

    /// The profile and the numbers by hand, then the water goal when it changed.
    func save(_ p: FoodGoals.Profile, waterMl: Int?) async -> Bool {
        guard !demo else { return true }
        let ok: Bool? = await run {
            let json: [String: Any] = [
                "height_cm": p.heightCm.map { $0 as Any } ?? NSNull(),
                "birth_date": p.birthDate.map { $0 as Any } ?? NSNull(),
                "sex": p.sex.map { $0 as Any } ?? NSNull(),
                "activity": p.activity,
                "target_weight_kg": p.targetWeightKg.map { $0 as Any } ?? NSNull(),
                "pace_kg_per_week": p.paceKgPerWeek,
                "manual_weight_kg": p.manualWeightKg.map { $0 as Any } ?? NSNull(),
                "kcal_override": p.kcalOverride.map { $0 as Any } ?? NSNull(),
                "protein_override_g": p.proteinOverrideG.map { $0 as Any } ?? NSNull(),
                "fat_override_g": p.fatOverrideG.map { $0 as Any } ?? NSNull(),
                "carbs_override_g": p.carbsOverrideG.map { $0 as Any } ?? NSNull(),
            ]
            self.goals = try await self.ask("PUT", "food/goals", json, query: ["tz": Day.zone])
            if let waterMl { _ = try await LifeOS.shared.call("PUT", "food/water/goal", body: try Self.body(["ml": waterMl])) }
            Link.shared.touched("food")
            return true
        }
        return ok ?? false
    }

    /// A product made or changed (`id` nil: a new one).
    func saveItem(id: String?, _ json: [String: Any]) async -> Bool {
        guard !demo else { return true }
        let ok: Bool? = await run {
            _ = try await LifeOS.shared.call(id == nil ? "POST" : "PATCH", "food/items" + (id.map { "/" + $0 } ?? ""),
                                             body: try Self.body(json))
            Link.shared.touched("food/items")
            return true
        }
        return ok ?? false
    }

    func deleteItem(_ id: String) async -> Bool {
        guard !demo else { return true }
        let ok: Bool? = await run {
            _ = try await LifeOS.shared.call("DELETE", "food/items/\(id)")
            Link.shared.touched("food/items")
            return true
        }
        return ok ?? false
    }

    /// Any write online at once (DELETE without a body); the section's
    /// answers go old.
    func send(_ method: String, _ path: String, _ json: [String: Any]? = nil) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
            _ = try await LifeOS.shared.call(method, path, body: body)
            Link.shared.touched("food")
            return true
        } catch {
            problem = SettingsModel.say(error)
            return false
        }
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

    private func ask<T: Decodable>(_ method: String, _ path: String, _ json: [String: Any]?,
                                   query: [String: String] = [:]) async throws -> T {
        let body = try json.map(Self.body)
        return try Wire.decode(T.self, from: try await LifeOS.shared.call(method, path, query: query, body: body))
    }

    nonisolated static func body(_ json: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: json)
    }

    // MARK: Words

    nonisolated static let activities = ["sedentary", "light", "moderate", "active", "very_active"]

    nonisolated static func activityTitle(_ a: String) -> String {
        switch a {
        case "sedentary": "Сидячая"
        case "light": "Легкая"
        case "moderate": "Средняя"
        case "active": "Высокая"
        case "very_active": "Очень высокая"
        default: a
        }
    }

    nonisolated static func missingTitle(_ f: String) -> String {
        switch f {
        case "height_cm": "рост"
        case "birth_date": "дата рождения"
        case "sex": "пол"
        case "target_weight_kg": "целевой вес"
        case "weight": "текущий вес"
        default: f
        }
    }

    /// "2 000 ккал · белок 120 г · жиры 70 г · углеводы 210 г".
    nonisolated static func line(_ m: FoodGoals.Macros) -> String {
        "\(Num.int(Int(m.kcal.rounded()))) ккал · белок \(Int(m.proteinG.rounded())) г · жиры \(Int(m.fatG.rounded())) г"
            + " · углеводы \(Int(m.carbsG.rounded())) г"
    }

    /// A number typed by hand ("82,5"), nil for an empty field.
    nonisolated static func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: ""))
    }

    nonisolated static let demoGoals = FoodGoals(
        profile: .init(heightCm: 181, birthDate: "1990-05-14", sex: "male", activity: "light", targetWeightKg: 78,
                       paceKgPerWeek: -0.4, manualWeightKg: nil, kcalOverride: nil, proteinOverrideG: 120,
                       fatOverrideG: nil, carbsOverrideG: nil),
        weight: .init(kg: 81.5, source: "scale"), missing: [],
        computed: .init(kcal: 2_010, proteinG: 147, fatG: 67, carbsG: 210),
        targets: .init(kcal: 2_010, proteinG: 120, fatG: 67, carbsG: 237))
}

// MARK: Goals sheet

/// The goals: what is in force, the profile it is computed from, the
/// numbers set by hand over it, and the water of a day.
struct FoodGoalsSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var p: FoodGoals.Profile?
    @State private var height = ""
    @State private var born = Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now
    @State private var hasBirth = false
    @State private var sex = 0
    @State private var activity = 1
    @State private var target = ""
    @State private var pace = ""
    @State private var manual = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var fat = ""
    @State private var carbs = ""
    @State private var water = ""

    private var setup: FoodSetup { shell.foodSetup }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Цели питания") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if let g = setup.goals {
                        if let t = g.targets {
                            Text(FoodSetup.line(t)).font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                        }
                        if !g.missing.isEmpty {
                            Text("Для расчета не хватает: " + g.missing.map(FoodSetup.missingTitle).joined(separator: ", "))
                                .font(Typo.meta).foregroundStyle(Palette.alert)
                        } else if let c = g.computed {
                            Text("Расчет: " + FoodSetup.line(c)).font(Typo.meta).foregroundStyle(Palette.ink2)
                        }
                        form(g)
                    } else if let problem = setup.problem {
                        Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)
                    } else {
                        Placeholder(height: 52); Placeholder(height: 52)
                    }
                }
                .padding(Space.edge)
            }
        }
        .task {
            await setup.loadGoals()
            if let g = setup.goals { fill(g) }
            water = String(shell.food.day.waterGoalMl)
        }
    }

    @ViewBuilder private func form(_ g: FoodGoals) -> some View {
        BlockTitle(title: "Профиль")
        FormNumber(title: "Рост", unit: "см", text: $height, keyboard: .numberPad)
        FormNumber(title: "Целевой вес", unit: "кг", text: $target)
        Pills(items: ["Мужской", "Женский"], selected: $sex)
        Toggle("Дата рождения", isOn: $hasBirth.animation(.snappy)).font(Typo.body).tint(Palette.ink)
        if hasBirth { FormDate(title: "Дата", date: $born) }
        Text("Активность").font(Typo.meta).foregroundStyle(Palette.ink2)
        Pills(items: FoodSetup.activities.map(FoodSetup.activityTitle), selected: $activity)
        FormNumber(title: "Темп в неделю", unit: "кг", text: $pace, keyboard: .numbersAndPunctuation)
        Text("Минус худеть, плюс набирать, 0 держать вес.").font(Typo.meta).foregroundStyle(Palette.ink2)
        if g.weight.source == "scale", let kg = g.weight.kg {
            Text("Текущий вес с весов: \(Num.trim(kg)) кг").font(Typo.meta).foregroundStyle(Palette.ink2)
        } else {
            FormNumber(title: "Текущий вес (весов нет)", unit: "кг", text: $manual)
        }

        BlockTitle(title: "Вручную, поверх расчета")
        Text("Пустое поле: цифра из расчета.").font(Typo.meta).foregroundStyle(Palette.ink2)
        FormNumber(title: "Калории", unit: "ккал", text: $kcal, keyboard: .numberPad)
        FormNumber(title: "Белок", unit: "г", text: $protein, keyboard: .numberPad)
        FormNumber(title: "Жиры", unit: "г", text: $fat, keyboard: .numberPad)
        FormNumber(title: "Углеводы", unit: "г", text: $carbs, keyboard: .numberPad)

        BlockTitle(title: "Вода")
        FormNumber(title: "В день, от 500 до 8000", unit: "мл", text: $water, keyboard: .numberPad)

        FormSave(title: "Сохранить", ready: true, busy: setup.busy, problem: setup.problem) {
            guard var p else { return }
            p.heightCm = Int(height)
            p.birthDate = hasBirth ? Day.string(from: born) : nil
            p.sex = ["male", "female"][sex]
            p.activity = FoodSetup.activities[activity]
            p.targetWeightKg = FoodSetup.number(target)
            p.paceKgPerWeek = FoodSetup.number(pace) ?? 0
            p.manualWeightKg = FoodSetup.number(manual)
            p.kcalOverride = Int(kcal)
            p.proteinOverrideG = Int(protein)
            p.fatOverrideG = Int(fat)
            p.carbsOverrideG = Int(carbs)
            let ml = Int(water).flatMap { (500...8000).contains($0) && $0 != shell.food.day.waterGoalMl ? $0 : nil }
            Task {
                if await setup.save(p, waterMl: ml) {
                    await shell.food.reload()
                    dismiss()
                }
            }
        }
    }

    private func fill(_ g: FoodGoals) {
        let p = g.profile
        self.p = p
        height = p.heightCm.map(String.init) ?? ""
        if let b = p.birthDate, let d = Day.date(b) { born = d; hasBirth = true }
        sex = p.sex == "female" ? 1 : 0
        activity = FoodSetup.activities.firstIndex(of: p.activity) ?? 1
        target = p.targetWeightKg.map(Num.trim) ?? ""
        pace = p.paceKgPerWeek == 0 ? "" : Num.trim(p.paceKgPerWeek)
        manual = p.manualWeightKg.map(Num.trim) ?? ""
        kcal = p.kcalOverride.map(String.init) ?? ""
        protein = p.proteinOverrideG.map(String.init) ?? ""
        fat = p.fatOverrideG.map(String.init) ?? ""
        carbs = p.carbsOverrideG.map(String.init) ?? ""
    }
}

// MARK: Product sheet

/// One's own product: name, brand, per 100 g or 100 ml, energy and macros.
struct ProductSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let item: FoodItem?

    @State private var name = ""
    @State private var brand = ""
    @State private var per = 0
    @State private var kcal = ""
    @State private var protein = ""
    @State private var fat = ""
    @State private var carbs = ""

    private var setup: FoodSetup { shell.foodSetup }
    private var ready: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && FoodSetup.number(kcal) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: item == nil ? "Свой продукт" : "Продукт") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormField(prompt: "Название", text: $name)
                    FormField(prompt: "Бренд, если есть", text: $brand)
                    Pills(items: ["на 100 г", "на 100 мл"], selected: $per)
                    FormNumber(title: "Калории", unit: "ккал", text: $kcal)
                    FormNumber(title: "Белок", unit: "г", text: $protein)
                    FormNumber(title: "Жиры", unit: "г", text: $fat)
                    FormNumber(title: "Углеводы", unit: "г", text: $carbs)
                    FormSave(title: item == nil ? "Завести" : "Сохранить", ready: ready, busy: setup.busy,
                             problem: setup.problem) {
                        let json: [String: Any] = [
                            "name": name.trimmingCharacters(in: .whitespaces),
                            "brand": brand.trimmingCharacters(in: .whitespaces),
                            "per": per == 0 ? "100g" : "100ml",
                            "kcal": FoodSetup.number(kcal) ?? 0,
                            "protein_g": FoodSetup.number(protein) ?? 0,
                            "fat_g": FoodSetup.number(fat) ?? 0,
                            "carbs_g": FoodSetup.number(carbs) ?? 0,
                        ]
                        Task {
                            if await setup.saveItem(id: item?.id, json) {
                                await shell.food.reload()
                                dismiss()
                            }
                        }
                    }
                }
                .padding(Space.edge)
            }
        }
        .onAppear {
            guard let item else { return }
            name = item.name
            brand = item.brand
            per = item.per == "100ml" ? 1 : 0
            kcal = Num.trim(item.kcal)
            protein = Num.trim(item.proteinG)
            fat = Num.trim(item.fatG)
            carbs = Num.trim(item.carbsG)
        }
    }
}

extension View {
    /// The look of the setup sheets: tall, rounded, on paper.
    func setupSheet() -> some View {
        presentationDetents([.large])
            .presentationCornerRadius(Radius.sheet)
            .presentationDragIndicator(.visible)
            .presentationBackground(Palette.paper)
    }
}
