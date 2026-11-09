import Foundation
import Testing
@testable import LifeOS

struct WordsTests {
    @Test func plural() {
        #expect(Words.records(1) == "1 запись")
        #expect(Words.records(3) == "3 записи")
        #expect(Words.records(12) == "12 записей")
        #expect(Words.records(21) == "21 запись")
        #expect(Words.records(22) == "22 записи")
        #expect(Words.records(0) == "0 записей")
        #expect(Words.accounts(2) == "2 счета")
        #expect(Words.accounts(1) == "1 счет")
        #expect(Words.accounts(5) == "5 счетов")
    }

    @Test func duration() {
        #expect(Words.duration(432) == "7 ч 12")
        #expect(Words.duration(45) == "45 мин")
        #expect(Words.duration(420) == "7 ч 00")
    }

    @Test func dayLabel() {
        #expect(Words.dayLabel(Day.string()) == "сегодня")
        #expect(Words.dayLabel(Day.string(-1)) == "вчера")
        #expect(Words.dayLabel("2026-11-05") == "5 нояб.")
        #expect(Words.dayLabel("2020-05-07") == "7 мая")
        #expect(Words.dayLabel("bad") == "bad")
        // Against a given today, not the clock.
        #expect(Words.dayLabel("2026-11-04", today: "2026-11-04") == "сегодня")
        #expect(Words.dayLabel("2026-11-03", today: "2026-11-04") == "вчера")
        #expect(Words.dayLabel("2026-03-01", today: "2026-03-02") == "вчера")
        #expect(Words.dayLabel("2026-11-02", today: "2026-11-04") == "2 нояб.")
    }

    @Test func monthName() {
        let d = Day.calendar.date(from: DateComponents(year: 2026, month: 11, day: 9))!
        #expect(Words.monthName(d) == "ноябрь")
    }
}
