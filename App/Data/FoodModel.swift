import Foundation
import Observation

/// The Food screen: the day's diary by meal with its totals and targets,
/// water in one tap, what is eaten often and the person's own products.
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET food/day (totals, meals,
/// targets), GET food/water (the day's water and its goal), GET food/recent
/// (the chips "Часто ешь") and GET food/items (the "Продукты" list). Writes:
/// POST food/water {date, add_ml} and POST food/entries {date, meal, item_id,
/// grams}, through the outbox.
@MainActor
@Observable
final class FoodModel {
    /// One meal of the day, a row of the diary.
    struct Meal: Identifiable, Equatable {
        /// The API's key: breakfast, lunch, snack or dinner.
        let id: String
        let title: String
        /// When its first entry was written, "8:40".
        var time: String?
        var kcal: Int?
        /// The names of its entries, in order.
        var names: [String] = []

        /// "Омлет, хлеб, кофе": at most three names, then "и еще N".
        var items: String? {
            guard !names.isEmpty else { return nil }
            let shown = names.prefix(3).joined(separator: ", ")
            return names.count > 3 ? "\(shown) и еще \(names.count - 3)" : shown
        }
    }

    /// Everything the screen draws, for one day.
    struct Snapshot {
        var kcal: Double = 0
        var kcalTarget: Int?
        var protein: Double = 0
        var fat: Double = 0
        var carbs: Double = 0
        var proteinTarget: Int?
        var fatTarget: Int?
        var carbsTarget: Int?
        /// Always four, in the order of the day: Завтрак, Обед, Перекус, Ужин.
        var meals: [Meal] = FoodModel.order.map { Meal(id: $0.key, title: $0.title) }
        var waterMl = 0
        var waterGoalMl = 2000
        var frequent: [FoodItem] = []
        var products: [FoodItem] = []
        var entries = 0

        /// Nothing written on the day yet.
        var empty: Bool { entries == 0 }
    }

    private(set) var phase: Phase = .loading
    private(set) var day = Snapshot()
    /// The day's diary rows as served, by meal key, for their editing.
    private(set) var diary: [String: [FoodDay.Entry]] = [:]

    /// The "План" pill's meal plan.
    let plan: FoodPlanModel

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()
    /// The day as the server gave it, before the outbox is laid over.
    private var served = Snapshot()
    private var servedDate = ""

    init(demo: Bool) {
        self.demo = demo
        plan = FoodPlanModel(demo: demo)
        if demo {
            served = .demo
            servedDate = Snapshot.demoDate
            day = .demo
            diary = Self.demoDiary
            phase = .shown
        }
    }

    var date: String { demo ? Snapshot.demoDate : Day.string() }

    func reload() async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let date = self.date
        let q = ["date": date, "tz": Day.zone]

        async let food: FoodDay? = fetch("food/day", q)
        async let water: FoodWater? = fetch("food/water", q)
        async let recent: [FoodItem]? = fetch("food/recent")
        async let items: [FoodItem]? = fetch("food/items", ["limit": "50"])
        async let planned: Void = plan.reload(date: date)
        let (f, w, r, i, _) = await (food, water, recent, items, planned)
        // Asked after the day came: a write the day already holds is not laid over it again.
        await link.outbox.checkApplied()
        guard ticket == self.ticket else { return }

        let nothing = f == nil && w == nil && r == nil && i == nil
        if nothing && phase == .loading && link.offline { return }

        // A source that failed keeps what it showed on this day; only a new
        // day starts empty.
        var s = servedDate == date ? served : Snapshot()
        if let f {
            s.kcal = f.totals.kcal
            s.protein = f.totals.proteinG
            s.fat = f.totals.fatG
            s.carbs = f.totals.carbsG
            s.kcalTarget = f.targets?.kcal
            s.proteinTarget = f.targets?.proteinG
            s.fatTarget = f.targets?.fatG
            s.carbsTarget = f.targets?.carbsG
            s.entries = f.totals.entries
            s.meals = Self.rows(f)
            diary = ["breakfast": f.meals.breakfast, "lunch": f.meals.lunch, "snack": f.meals.snack,
                     "dinner": f.meals.dinner]
            s.waterMl = f.waterMl ?? 0
        }
        if let w {
            s.waterMl = w.ml
            s.waterGoalMl = w.goalMl
        }
        s.frequent = Array((r ?? []).prefix(8))
        s.products = i ?? []

        served = s
        servedDate = date
        day = overlaid()
        phase = .shown
    }

    /// Water on the day shown: a glass, 250 ml, by default; a negative
    /// amount takes some back (the input sheet's "Отменить").
    func addWater(ml: Int = 250) {
        guard ml != 0 else { return }
        let effect = Effect.water(date: servedDate, ml: ml)
        write(Write("POST", "food/water", json: ["date": servedDate, "add_ml": ml], effect: effect), effect)
    }

    /// One serving of a product (its first serving, else 100 g) to the meal
    /// the time of day asks for.
    func add(_ item: FoodItem, meal chosen: String? = nil) {
        let grams = item.servings.first?.grams ?? 100
        let meal = chosen ?? Self.meal(at: Day.calendar.component(.hour, from: .now)).key
        let effect = Effect.foodEntry(date: servedDate, meal: meal, name: item.name,
                                      kcal: item.kcal * grams / 100, proteinG: item.proteinG * grams / 100,
                                      fatG: item.fatG * grams / 100, carbsG: item.carbsG * grams / 100)
        let json: [String: Any] = ["date": servedDate, "meal": meal, "item_id": item.id, "grams": grams]
        write(Write("POST", "food/entries", json: json, effect: effect), effect)
    }

    /// A product by its barcode: the server copies it from Open Food Facts
    /// into the person's products (or has it already), then one serving goes
    /// to the diary. Needs the network. Returns the problem to show, nil on
    /// success; the example day does nothing.
    func addScanned(code: String) async -> String? {
        if case .problem(let text) = await scan(code: code, meal: nil) { return text }
        return nil
    }

    /// What a scan came to: the product put in the diary, or what to tell.
    enum Scanned {
        case added(String)
        case problem(String)
    }

    /// The same, to a meal the caller chose (the add sheet's), and with the
    /// product's name back.
    func scan(code: String, meal: String?) async -> Scanned {
        guard !demo else { return .added("Продукт") }
        guard Self.validCode(code) else { return .problem("Штрихкод — только цифры, до 20") }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["code": code])
            let data = try await LifeOS.shared.call("POST", "food/items/from-off", body: body)
            link.reached()
            let item = try Wire.decode(FoodItem.self, from: data)
            guard phase == .shown else { return .problem("Дневник еще загружается. Попробуй через секунду.") }
            add(item, meal: meal)
            return .added(item.name)
        } catch LifeOS.Failure.api(let status, let code, _) where status == 404 && code == "off_product" {
            return .problem("Штрихкод не найден в Open Food Facts")
        } catch LifeOS.Failure.transport {
            link.lost()
            return .problem("Нет сети. Попробуй, когда появится")
        } catch {
            return .problem("Не получилось добавить продукт")
        }
    }

    /// A planned meal written to the diary as planned: its name and numbers,
    /// to its own meal.
    func addPlanned(_ row: FoodPlanRow) {
        let effect = Effect.foodEntry(date: servedDate, meal: row.meal, name: row.title, kcal: row.kcal,
                                      proteinG: row.proteinG ?? 0)
        var json: [String: Any] = ["date": servedDate, "meal": row.meal, "name": row.title, "kcal": row.kcal]
        if let p = row.proteinG { json["protein_g"] = p }
        write(Write("POST", "food/entries", json: json, effect: effect), effect)
    }

    /// The meal has something in the diary, the queued writes included.
    func eaten(_ meal: String) -> Bool {
        !(day.meals.first { $0.id == meal }?.names.isEmpty ?? true)
    }

    /// A barcode as the API takes it: 1 to 20 digits.
    nonisolated static func validCode(_ s: String) -> Bool {
        (1...20).contains(s.utf8.count) && s.utf8.allSatisfy { (48...57).contains($0) }
    }

    /// Shown at once; the write waits in the outbox. The example day takes
    /// the tap on screen only.
    private func write(_ w: Write, _ effect: Effect) {
        guard phase == .shown else { return }
        if demo {
            Self.apply([effect], to: &served, date: servedDate)
            day = served
            return
        }
        link.outbox.send(w)
        day = overlaid()
    }

    private func overlaid() -> Snapshot {
        var s = served
        Self.apply(link.outbox.effects, to: &s, date: servedDate)
        return s
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:]) async -> T? {
        try? await link.get(path, q)
    }

    // MARK: Building the day

    /// The meals by the clock, with their API keys.
    nonisolated static let order: [(key: String, title: String)] = [
        ("breakfast", "Завтрак"), ("lunch", "Обед"), ("snack", "Перекус"), ("dinner", "Ужин"),
    ]

    /// The meal the time of day asks for: 5–10 breakfast, 11–15 lunch,
    /// 16–17 a snack, else dinner.
    nonisolated static func meal(at hour: Int) -> (key: String, title: String) {
        switch hour {
        case 5..<11: order[0]
        case 11..<16: order[1]
        case 16..<18: order[2]
        default: order[3]
        }
    }

    /// The four rows of the diary: the time of the first entry, the sum of
    /// kcal and the names.
    nonisolated static func rows(_ day: FoodDay) -> [Meal] {
        let m = day.meals
        let byKey = ["breakfast": m.breakfast, "lunch": m.lunch, "snack": m.snack, "dinner": m.dinner]
        return order.map { key, title in
            let entries = byKey[key] ?? []
            guard !entries.isEmpty else { return Meal(id: key, title: title) }
            let first = entries.compactMap { Day.moment($0.loggedAt) }.min()
            let kcal = entries.reduce(0) { $0 + $1.kcal }
            return Meal(id: key, title: title, time: first.map(Day.clock),
                        kcal: Int(kcal.rounded()), names: entries.map(\.name))
        }
    }

    /// The writes still in the outbox laid over the served day: only those
    /// of `date` count.
    nonisolated static func apply(_ effects: [Effect], to s: inout Snapshot, date: String) {
        for effect in effects {
            switch effect {
            case let .water(d, ml) where d == date:
                s.waterMl = max(0, s.waterMl + ml)
            case let .foodEntry(d, meal, name, kcal, protein, fat, carbs) where d == date:
                s.kcal += kcal
                s.protein += protein
                s.fat += fat ?? 0
                s.carbs += carbs ?? 0
                s.entries += 1
                guard let i = s.meals.firstIndex(where: { $0.id == meal }) else { continue }
                s.meals[i].kcal = (s.meals[i].kcal ?? 0) + Int(kcal.rounded())
                s.meals[i].names.append(name)
            default:
                continue
            }
        }
    }
}

extension FoodModel.Snapshot {
    /// The day the design was drawn on: Monday, 9 November, in Almaty.
    nonisolated static let demoDate = "2026-11-09"

    /// Shown with the -demo launch argument (tools/shots.sh).
    static let demo: Self = {
        func item(_ id: String, _ name: String, _ kcal: Double, _ protein: Double, _ grams: Double) -> FoodItem {
            FoodItem(id: id, name: name, brand: "", per: "100g", kcal: kcal, proteinG: protein, fatG: 0, carbsG: 0,
                     servings: [.init(label: "порция", grams: grams)])
        }
        let frequent = [
            item("1", "Капучино", 40, 2, 250), item("2", "Творог 5%", 121, 17, 180),
            item("3", "Банан", 89, 1, 120), item("4", "Курица гриль", 190, 29, 150),
            item("5", "Гречка", 110, 4, 200), item("6", "Яблоко", 52, 0.3, 150),
        ]
        return Self(
            kcal: 1240, kcalTarget: 2000, protein: 58, fat: 44, carbs: 142,
            proteinTarget: 120, fatTarget: 70, carbsTarget: 220,
            meals: [
                .init(id: "breakfast", title: "Завтрак", time: "8:40", kcal: 520, names: ["Омлет", "хлеб", "кофе"]),
                .init(id: "lunch", title: "Обед", time: "13:15", kcal: 720, names: ["Плов", "салат"]),
                .init(id: "snack", title: "Перекус"),
                .init(id: "dinner", title: "Ужин"),
            ],
            waterMl: 1250, waterGoalMl: 2000, frequent: frequent, products: frequent, entries: 5)
    }()
}

extension FoodModel {
    /// One line of the demo meal plan: when, what, how much, and whether the
    /// diary already has it.
    struct PlanMeal {
        let time: String
        let title: String
        let kcal: Int
        let eaten: Bool
    }

    /// The "План" pill exists only with -demo 1: the site has no meal plan
    /// module, so this is the design's example day.
    static let demoPlan: [PlanMeal] = [
        .init(time: "8:30", title: "Овсянка, ягоды, яйца", kcal: 540, eaten: true),
        .init(time: "13:00", title: "Курица, рис, овощи", kcal: 680, eaten: true),
        .init(time: "16:30", title: "Творог, банан", kcal: 320, eaten: false),
        .init(time: "19:30", title: "Рыба, картофель, салат", kcal: 560, eaten: false),
    ]
}

extension FoodModel {
    /// The demo's breakfast, row by row (the meal sheet reads them).
    static let demoDiary: [String: [FoodDay.Entry]] = [
        "breakfast": [
            .init(id: "e1", meal: "breakfast", name: "Омлет", grams: 180, itemId: "i1", kcal: 290, proteinG: 20,
                  loggedAt: "2026-11-09T03:40:00Z"),
            .init(id: "e2", meal: "breakfast", name: "Хлеб", grams: 60, itemId: "i2", kcal: 160, proteinG: 5,
                  loggedAt: "2026-11-09T03:40:00Z"),
            .init(id: "e3", meal: "breakfast", name: "Кофе с молоком", grams: nil, itemId: nil, kcal: 70, proteinG: 3,
                  loggedAt: "2026-11-09T03:41:00Z"),
        ],
    ]
}
