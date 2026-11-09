import SwiftUI

/// Example data for the design: a Monday, 9 November, in Almaty. Nothing here
/// comes from the API yet.
enum Sample {
    static let plan: [(String, String, Int, Bool)] = [
        ("8:30", "Овсянка, ягоды, яйца", 540, true),
        ("13:00", "Курица, рис, овощи", 680, true),
        ("16:30", "Творог, банан", 320, false),
        ("19:30", "Рыба, картофель, салат", 560, false),
    ]

    struct Section { let title: String; let note: String }
    static let sections: [Section] = [
        .init(title: "Задачи", note: "3 на сегодня, 1 просрочена"),
        .init(title: "Привычки", note: "2 из 4 сегодня"),
        .init(title: "Цели", note: "AWS SAA: 64%"),
        .init(title: "Поездки", note: "Тбилиси через 18 дней"),
        .init(title: "Заметки", note: "Входящее: 5"),
    ]
}
