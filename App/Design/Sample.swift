import SwiftUI

/// Example data for the design: a Monday, 9 November, in Almaty. Nothing here
/// comes from the API yet.
enum Sample {
    struct Next: Identifiable {
        let id = UUID()
        let time: String
        let title: String
        let kind: String
        var ani = false
    }

    static let next: [Next] = [
        .init(time: "15:00", title: "Созвон с клиентом", kind: "встреча", ani: true),
        .init(time: "18:00", title: "Отправить счет", kind: "задача"),
        .init(time: "18:30", title: "Ноги", kind: "по программе"),
        .init(time: "21:00", title: "Чтение, 20 минут", kind: "привычка"),
    ]

    struct Habit: Identifiable {
        let id = UUID()
        let title: String
        let done: Bool
        var count: String?
    }

    static let habits: [Habit] = [
        .init(title: "Вода", done: false, count: "5/8"),
        .init(title: "Растяжка", done: true),
        .init(title: "Чтение", done: false),
        .init(title: "Без сахара", done: true),
    ]

    struct Meal: Identifiable {
        let id = UUID()
        let title: String
        let time: String?
        let kcal: Int?
        let items: String?
    }

    static let meals: [Meal] = [
        .init(title: "Завтрак", time: "8:40", kcal: 520, items: "Омлет, хлеб, кофе"),
        .init(title: "Обед", time: "13:15", kcal: 720, items: "Плов, салат"),
        .init(title: "Перекус", time: nil, kcal: nil, items: nil),
        .init(title: "Ужин", time: nil, kcal: nil, items: nil),
    ]

    static let frequent = ["Капучино", "Творог 5%", "Банан", "Курица гриль", "Гречка", "Яблоко"]

    struct PlanDay: Identifiable {
        let id = UUID()
        let day: String
        let meals: [(String, String, Int)]
    }

    static let plan: [(String, String, Int, Bool)] = [
        ("8:30", "Овсянка, ягоды, яйца", 540, true),
        ("13:00", "Курица, рис, овощи", 680, true),
        ("16:30", "Творог, банан", 320, false),
        ("19:30", "Рыба, картофель, салат", 560, false),
    ]

    struct Category: Identifiable {
        let id = UUID()
        let title: String
        let spent: Int
        let currency: String
        var budget: Int?
    }

    static let categories: [Category] = [
        .init(title: "Еда", spent: 61_200, currency: "₸", budget: 90_000),
        .init(title: "Кафе", spent: 23_800, currency: "₸", budget: 20_000),
        .init(title: "Транспорт", spent: 9_600, currency: "₸", budget: 15_000),
        .init(title: "Жилье", spent: 80_000, currency: "₸", budget: 80_000),
        .init(title: "Здоровье", spent: 11_800, currency: "₸"),
        .init(title: "Подписки", spent: 24, currency: "$", budget: 40),
    ]

    struct Account: Identifiable {
        let id = UUID()
        let title: String
        let bank: String
        let balance: String
        let currency: String
    }

    static let accounts: [Account] = [
        .init(title: "Kaspi Gold", bank: "Kaspi", balance: "412 300", currency: "₸"),
        .init(title: "Наличные", bank: "", balance: "28 000", currency: "₸"),
        .init(title: "Freedom USD", bank: "Freedom", balance: "1 840", currency: "$"),
        .init(title: "Wise EUR", bank: "Wise", balance: "620", currency: "€"),
    ]

    struct Income: Identifiable {
        let id = UUID()
        let title: String
        let date: String
        let amount: String
        let currency: String
    }

    static let incomes: [Income] = [
        .init(title: "Зарплата", date: "5 нояб.", amount: "980 000", currency: "₸"),
        .init(title: "Upwork, клиент A", date: "3 нояб.", amount: "1 200", currency: "$"),
        .init(title: "Кэшбэк Kaspi", date: "1 нояб.", amount: "4 120", currency: "₸"),
    ]

    struct Exercise: Identifiable {
        let id = UUID()
        let title: String
        let last: String
        var sets: [(Double, Int, Bool)]
    }

    static let session: [Exercise] = [
        .init(title: "Присед со штангой", last: "прошлый: 80 × 8, 80 × 8, 80 × 7",
              sets: [(60, 10, true), (80, 8, true), (80, 8, false), (80, 8, false)]),
        .init(title: "Румынская тяга", last: "прошлый: 70 × 10 × 3", sets: [(70, 10, false), (70, 10, false), (70, 10, false)]),
        .init(title: "Выпады", last: "прошлый: 16 × 12 × 3", sets: [(16, 12, false), (16, 12, false), (16, 12, false)]),
    ]

    struct Section { let title: String; let note: String }
    static let sections: [Section] = [
        .init(title: "Задачи", note: "3 на сегодня, 1 просрочена"),
        .init(title: "Привычки", note: "2 из 4 сегодня"),
        .init(title: "Цели", note: "AWS SAA: 64%"),
        .init(title: "Поездки", note: "Тбилиси через 18 дней"),
        .init(title: "Заметки", note: "Входящее: 5"),
    ]

    static let sleep: [Double] = [6.5, 7.1, 5.9, 7.4, 6.8, 7.9, 7.2]
    static let weight: [Double] = [82.4, 82.1, 82.3, 81.8, 81.9, 81.6, 81.4]
    static let steps: [Double] = [6200, 9100, 4300, 11200, 8700, 7600, 3900]
    static let pulse: [Double] = [61, 60, 62, 59, 58, 59, 58]

    /// The meal the time of day asks for.
    static func meal(at hour: Int) -> String {
        switch hour {
        case 5..<11: "Завтрак"
        case 11..<16: "Обед"
        case 16..<18: "Перекус"
        default: "Ужин"
        }
    }
}
