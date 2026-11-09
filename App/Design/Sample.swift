import SwiftUI

/// Example data for the design: a Monday, 9 November, in Almaty. Nothing here
/// comes from the API yet.
enum Sample {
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
}
