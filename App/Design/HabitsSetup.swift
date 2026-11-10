import Observation
import SwiftUI

// MARK: Wire (life-os-cpp src/api/HabitsController.cpp, src/api/MetricsController.cpp)

/// A habit as GET habits lists it.
struct HabitItem: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    /// daily or weekly.
    let schedule: String
    let perWeek: Int?
    /// With a source: the value the day is compared with.
    let goal: Double?
    let unit: String
    /// manual, or a catalog id (fitness:steps).
    let source: String
    /// at_least or at_most.
    let direction: String?
    /// Manual only: the amount a day must reach.
    let target: Double?
    let archivedAt: String?
}

/// A daily series of GET metrics a habit can follow.
struct MetricSeries: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let label: String
    /// The label in Russian (life-os-cpp feat/ios-small-api); absent before.
    var labelRu: String? = nil
    let unit: String
    /// A day with a value counts by itself: no goal needed.
    let presence: Bool
    let available: Bool
}

// MARK: Model

/// The habits to set up: made, changed, archived, deleted.
///
/// Sources: GET habits, GET metrics. Online at once: POST habits, PATCH
/// habits/{id}, POST habits/{id}/archive, DELETE habits/{id}; Today reloads
/// past its cache after.
@MainActor
@Observable
final class HabitsSetup {
    private(set) var habits: [HabitItem] = []
    private(set) var series: [MetricSeries] = []
    private(set) var busy = false
    private(set) var problem: String?
    private let demo: Bool

    init(demo: Bool) {
        self.demo = demo
        if demo {
            habits = Self.demoHabits
            series = Self.demoSeries
        }
    }

    func load() async {
        guard !demo else { return }
        async let h: [HabitItem]? = try? await Link.shared.get("habits", ["tz": Day.zone], fresh: true)
        async let s: [MetricSeries]? = try? await Link.shared.get("metrics")
        let (list, cat) = await (h, s)
        if let list { habits = list.filter { $0.archivedAt == nil } }
        if let cat { series = cat.filter { !$0.id.hasPrefix("habits:") || $0.id == "habits:mood" } }
    }

    func send(_ method: String, _ path: String, _ json: [String: Any]? = nil) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
            _ = try await LifeOS.shared.call(method, path, query: ["tz": Day.zone], body: body)
            Link.shared.touched("habits")
            await load()
            return true
        } catch {
            problem = SettingsModel.say(error)
            return false
        }
    }

    // MARK: Words

    /// The series' name in Russian: the server's `label_ru`, else the common
    /// series named here, else the catalog's English label.
    nonisolated static func seriesTitle(_ s: MetricSeries) -> String {
        let names = [
            "fitness:steps": "Шаги", "fitness:distance": "Дистанция", "fitness:active_minutes": "Активные минуты",
            "fitness:active_kcal": "Активные калории", "fitness:floors": "Этажи", "fitness:sleep": "Сон",
            "fitness:sleep_duration": "Время в кровати", "fitness:sleep_score": "Оценка сна",
            "fitness:weight": "Взвешивание", "fitness:resting_hr": "Пульс в покое",
            "fitness:band_workouts": "Тренировки на браслете", "fitness:band_workout_minutes": "Время тренировок",
            "food:kcal": "Калории из еды", "food:protein": "Белок", "food:fat": "Жиры", "food:carbs": "Углеводы",
            "food:fiber": "Клетчатка", "food:sugar": "Сахар", "food:salt": "Соль", "food:water": "Вода",
            "habits:mood": "Настроение", "tape:waist": "Талия",
        ]
        if let ru = s.labelRu, !ru.isEmpty { return ru }
        return names[s.id] ?? s.label
    }

    nonisolated static func unitTitle(_ u: String) -> String {
        switch u {
        case "steps": "шагов"
        case "m": "м"
        case "kcal": "ккал"
        case "min": "мин"
        case "h": "ч"
        case "g": "г"
        case "ml": "мл"
        case "kg": "кг"
        case "bpm": "уд/мин"
        case "floors": "этажей"
        case "workouts": "трен."
        case "cm": "см"
        default: u
        }
    }

    /// "каждый день · 8 000 шагов", "3 раза в неделю".
    nonisolated static func note(_ h: HabitItem, series: [MetricSeries]) -> String {
        var parts = [h.schedule == "weekly"
            ? (h.perWeek.map { Words.plural($0, "раз", "раза", "раз") } ?? "") + " в неделю" : "каждый день"]
        if h.source == "manual" {
            if let t = h.target { parts.append(Num.trim(t) + (h.unit.isEmpty ? "" : " " + h.unit)) }
        } else {
            let s = series.first { $0.id == h.source }
            var line = s.map(seriesTitle) ?? h.source
            if let g = h.goal {
                line += (h.direction == "at_most" ? ": не больше " : ": от ") + Num.trim(g)
                // "Шаги: от 10 000", not "шагов" twice.
                if let u = s?.unit, !u.isEmpty, u != "steps" { line += " " + unitTitle(u) }
            }
            parts.append(line)
        }
        return parts.joined(separator: " · ")
    }

    nonisolated static let demoHabits: [HabitItem] = [
        .init(id: "1", name: "Вода", schedule: "daily", perWeek: nil, goal: nil, unit: "мл", source: "manual",
              direction: nil, target: 2000, archivedAt: nil),
        .init(id: "2", name: "10 000 шагов", schedule: "daily", perWeek: nil, goal: 10_000, unit: "",
              source: "fitness:steps", direction: "at_least", target: nil, archivedAt: nil),
        .init(id: "3", name: "Тренировка", schedule: "weekly", perWeek: 3, goal: nil, unit: "", source: "manual",
              direction: nil, target: nil, archivedAt: nil),
        .init(id: "4", name: "Без сахара", schedule: "daily", perWeek: nil, goal: nil, unit: "", source: "manual",
              direction: nil, target: nil, archivedAt: nil),
    ]

    nonisolated static let demoSeries: [MetricSeries] = [
        .init(id: "fitness:steps", label: "Steps", unit: "steps", presence: false, available: true),
        .init(id: "fitness:sleep", label: "Sleep", unit: "h", presence: false, available: true),
        .init(id: "food:sugar", label: "Sugar", unit: "g", presence: false, available: true),
        .init(id: "fitness:weight", label: "Weight", unit: "kg", presence: true, available: true),
    ]
}

// MARK: Sheets

/// The habits: each opens its editor; a new one at the end.
struct HabitsSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var editing: HabitEdit?

    private var setup: HabitsSetup { shell.habitsSetup }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Привычки") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Card {
                        ForEach(Array(setup.habits.enumerated()), id: \.element.id) { i, h in
                            Button { editing = HabitEdit(habit: h) } label: {
                                Row(title: h.name, subtitle: HabitsSetup.note(h, series: setup.series), first: i == 0) {
                                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Palette.ink3)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        Button { editing = HabitEdit(habit: nil) } label: {
                            Row(title: "Новая привычка", first: setup.habits.isEmpty) {
                                Image(systemName: "plus").foregroundStyle(Palette.ink2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Space.edge)
            }
        }
        .task { await setup.load() }
        .sheet(item: $editing) { HabitEditor(habit: $0.habit).setupSheet() }
    }
}

struct HabitEdit: Identifiable {
    let id = UUID()
    let habit: HabitItem?
}

/// A habit: its name, how often, ticked by hand (with a daily amount) or
/// by a series of data (with a goal and its direction).
struct HabitEditor: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let habit: HabitItem?

    @State private var name = ""
    @State private var weekly = 0
    @State private var perWeek = 3
    @State private var fromData = 0
    @State private var series: String?
    @State private var goal = ""
    @State private var atMost = 0
    @State private var target = ""
    @State private var unit = ""
    @State private var sure = false

    private var setup: HabitsSetup { shell.habitsSetup }
    private var chosen: MetricSeries? { setup.series.first { $0.id == series } }
    private var ready: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if fromData == 1 {
            guard let s = chosen else { return false }
            return s.presence || (FoodSetup.number(goal) ?? 0) > 0
        }
        return target.isEmpty || (FoodSetup.number(target) ?? 0) > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: habit == nil ? "Новая привычка" : "Привычка") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormField(prompt: "Название, например Без сахара", text: $name)
                    Pills(items: ["Каждый день", "Раз в неделю"], selected: $weekly)
                    if weekly == 1 {
                        Stepper(value: $perWeek, in: 1...7) {
                            Text(Words.plural(perWeek, "раз", "раза", "раз") + " в неделю").font(Typo.body)
                                .foregroundStyle(Palette.ink)
                        }
                        .frame(minHeight: 44)
                    }
                    Pills(items: ["Отмечаю сам", "Из данных"], selected: $fromData)
                    if fromData == 0 {
                        Text("Можно задать дневную норму: день засчитается, когда ее наберешь.").font(Typo.meta)
                            .foregroundStyle(Palette.ink2)
                        HStack(spacing: Space.s) {
                            FormNumber(title: "Норма", unit: "", text: $target)
                            FormField(prompt: "ед., мл", text: $unit).frame(width: 110)
                        }
                    } else {
                        seriesMenu
                        if let s = chosen, !s.presence {
                            Pills(items: ["Не меньше", "Не больше"], selected: $atMost)
                            FormNumber(title: "Цель за день", unit: HabitsSetup.unitTitle(s.unit), text: $goal)
                        } else if chosen != nil {
                            Text("День засчитается, если в нем есть запись.").font(Typo.meta).foregroundStyle(Palette.ink2)
                        }
                    }
                    FormSave(title: habit == nil ? "Завести" : "Сохранить", ready: ready, busy: setup.busy,
                             problem: setup.problem, action: save)
                    if let habit {
                        Button("В архив") {
                            Task { if await setup.send("POST", "habits/\(habit.id)/archive") { await done() } }
                        }
                        .font(Typo.callout).foregroundStyle(Palette.ink).frame(minHeight: 44)
                        Button(sure ? "Точно удалить вместе с отметками" : "Удалить", role: .destructive) {
                            guard sure else { sure = true; return }
                            Task { if await setup.send("DELETE", "habits/\(habit.id)") { await done() } }
                        }
                        .font(Typo.callout).foregroundStyle(Palette.alert).frame(minHeight: 44)
                    }
                }
                .padding(Space.edge)
            }
        }
        .onAppear(perform: fill)
    }

    private var seriesMenu: some View {
        Menu {
            ForEach(setup.series.filter(\.available)) { s in
                Button(HabitsSetup.seriesTitle(s)) { series = s.id }
            }
        } label: {
            HStack {
                Text("Данные").font(Typo.body).foregroundStyle(Palette.ink)
                Spacer()
                Text(chosen.map(HabitsSetup.seriesTitle) ?? "выбрать").font(Typo.body).foregroundStyle(Palette.ink2)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink3)
            }
            .padding(.horizontal, Space.l).frame(minHeight: 52)
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        }
    }

    private func fill() {
        guard let h = habit else { return }
        name = h.name
        weekly = h.schedule == "weekly" ? 1 : 0
        perWeek = h.perWeek ?? 3
        fromData = h.source == "manual" ? 0 : 1
        series = h.source == "manual" ? nil : h.source
        goal = h.goal.map(Num.trim) ?? ""
        atMost = h.direction == "at_most" ? 1 : 0
        target = h.target.map(Num.trim) ?? ""
        unit = h.unit
    }

    private func save() {
        var json: [String: Any] = [
            "name": name.trimmingCharacters(in: .whitespaces),
            "schedule": weekly == 1 ? "weekly" : "daily",
            "per_week": weekly == 1 ? perWeek as Any : NSNull(),
        ]
        if fromData == 1, let s = chosen {
            json["source"] = s.id
            json["goal"] = s.presence ? NSNull() : (FoodSetup.number(goal) as Any? ?? NSNull())
            json["direction"] = s.presence ? "at_least" : (atMost == 1 ? "at_most" : "at_least")
            json["target"] = NSNull()
            json["unit"] = ""
        } else {
            json["source"] = "manual"
            json["direction"] = "at_least"
            json["goal"] = NSNull()
            json["target"] = FoodSetup.number(target) as Any? ?? NSNull()
            json["unit"] = unit.trimmingCharacters(in: .whitespaces)
        }
        Task {
            let ok = habit == nil ? await setup.send("POST", "habits", json)
                : await setup.send("PATCH", "habits/\(habit!.id)", json)
            if ok { await done() }
        }
    }

    private func done() async {
        await shell.today.reload()
        dismiss()
    }
}
