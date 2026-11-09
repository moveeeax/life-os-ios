import Testing
@testable import LifeOS

struct DayTests {
    @Test func clockDropsLeadingZero() {
        #expect(Day.clock("08:30") == "8:30")
        #expect(Day.clock("18:00") == "18:00")
    }

    @Test func waitingDeclension() {
        #expect(OfflineStrip.waiting(1) == "1 запись ждет")
        #expect(OfflineStrip.waiting(2) == "2 записи ждут")
        #expect(OfflineStrip.waiting(5) == "5 записей ждут")
        #expect(OfflineStrip.waiting(11) == "11 записей ждут")
    }
}
