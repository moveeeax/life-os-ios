import Foundation
import Testing
@testable import LifeOS

/// Today at hh:mm, local time: the rules take the moment, never the clock.
private func at(_ hour: Int, _ minute: Int) -> Date {
    Day.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: .now)!
}

@MainActor struct CuesTests {
    @Test func meetingSoonWithoutLunch() {
        var f = FoodModel.Snapshot.demo
        f.meals[1] = .init(id: "lunch", title: "Обед")
        let c = AniCues.cues(today: .demo, food: f, body: .demo, money: .demo, now: at(14, 20))   // demo: созвон в 15:00
        #expect(c.first?.text == "Через 40 минут созвон. Пообедаем до него?")
        #expect(c.first?.kind == .food)
        #expect(c.first?.action == "Обед")
        #expect(c.first?.tab == .today)
    }

    @Test func lunchLoggedNoMeetingCue() {
        let c = AniCues.cues(today: .demo, food: .demo, body: .demo, money: nil, now: at(14, 20))
        #expect(!c.contains { $0.id == "meeting-soon" })
    }

    @Test func meetingTooFarOrOutsideLunch() {
        var f = FoodModel.Snapshot.demo
        f.meals[1] = .init(id: "lunch", title: "Обед")
        // 15:00 is 70 minutes away at 13:50, 5 minutes away at 14:55.
        #expect(!AniCues.cues(today: .demo, food: f, body: nil, money: nil, now: at(13, 50)).contains { $0.id == "meeting-soon" })
        #expect(!AniCues.cues(today: .demo, food: f, body: nil, money: nil, now: at(14, 55)).contains { $0.id == "meeting-soon" })
    }

    @Test func quietMorning() {
        var t = TodayModel.Snapshot.demo; t.next = []; t.sleepMinutes = 450
        var b = BodyModel.Snapshot.demo; b.lastMeasureDate = Day.string(-2)
        let f = FoodModel.Snapshot.demo
        #expect(AniCues.cues(today: t, food: f, body: b, money: nil, now: at(9, 0)).isEmpty)
    }

    @Test func mealMissing() {
        var t = TodayModel.Snapshot.demo; t.next = []
        var f = FoodModel.Snapshot.demo
        f.meals[1] = .init(id: "lunch", title: "Обед")
        let lunch = AniCues.cues(today: t, food: f, body: nil, money: nil, now: at(14, 0))
        #expect(lunch.first == Cue(id: "meal-missing-lunch", tab: .food, text: "Обед еще не записан. Запишем?",
                                    action: "Обед", kind: .food))
        // Lunch not missed yet at 13:00.
        #expect(AniCues.cues(today: t, food: f, body: nil, money: nil, now: at(13, 0)).isEmpty)
        let dinner = AniCues.cues(today: t, food: .demo, body: nil, money: nil, now: at(20, 30))
        #expect(dinner.first?.text == "Ужин еще не записан. Запишем?")
        #expect(dinner.first?.id == "meal-missing-dinner")
        var morning = FoodModel.Snapshot.demo
        morning.meals[0] = .init(id: "breakfast", title: "Завтрак")
        let breakfast = AniCues.cues(today: t, food: morning, body: nil, money: nil, now: at(11, 0))
        #expect(breakfast.first?.text == "Завтрак еще не записан. Запишем?")
        #expect(breakfast.first?.action == "Завтрак")
        #expect(breakfast.first?.id == "meal-missing-breakfast")
    }

    @Test func theLatestMealDecides() {
        var t = TodayModel.Snapshot.demo; t.next = []
        var f = FoodModel.Snapshot.demo
        f.meals[1] = .init(id: "lunch", title: "Обед")
        f.meals[3] = .init(id: "dinner", title: "Ужин", time: "19:40", kcal: 610, names: ["Суп"])
        // At 21:00 dinner is written: a skipped lunch is not brought up.
        #expect(!AniCues.cues(today: t, food: f, body: nil, money: nil, now: at(21, 0))
            .contains { $0.id.hasPrefix("meal-missing") })
        // At 15:00 lunch is the latest meal due, and it is missing.
        #expect(AniCues.cues(today: t, food: f, body: nil, money: nil, now: at(15, 0)).first?.id
            == "meal-missing-lunch")
    }

    @Test func sleepShort() {
        var t = TodayModel.Snapshot.demo; t.next = []
        var b = BodyModel.Snapshot.demo; b.sleepMinutes = 340; b.lastMeasureDate = Day.string(-1)
        let c = AniCues.cues(today: t, food: nil, body: b, money: nil, now: at(9, 0))
        #expect(c == [Cue(id: "sleep-short", tab: .body, text: "Спал 5 ч 40. Сегодня полегче: без тяжелых подходов?",
                          action: nil, kind: nil)])
    }

    @Test func measureStale() {
        var t = TodayModel.Snapshot.demo; t.next = []
        let now = at(9, 0)
        var b = BodyModel.Snapshot.demo; b.lastMeasureDate = Day.string(-12, from: now)
        #expect(AniCues.cues(today: t, food: nil, body: b, money: nil, now: now)
            == [Cue(id: "measure-stale", tab: .body, text: "Талию не мерили 12 дней. Сделаем сегодня?",
                    action: "Замер", kind: .measure)])
        b.lastMeasureDate = Day.string(-10, from: now)
        #expect(AniCues.cues(today: t, food: nil, body: b, money: nil, now: now).isEmpty)
        b.lastMeasureDate = nil
        #expect(AniCues.cues(today: t, food: nil, body: b, money: nil, now: now).first?.text
            == "Замеров еще нет. Сделаем первый?")
    }

    @Test func budgetOver() {
        var t = TodayModel.Snapshot.demo; t.next = []
        let c = AniCues.cues(today: t, food: nil, body: nil, money: .demo, now: at(9, 0))
        #expect(c == [Cue(id: "budget-over", tab: .money, text: "«Кафе» уже на \(Num.int(3800)) ₸ выше бюджета.",
                          action: nil, kind: nil)])
    }

    @Test func dismissTarget() {
        let all = AniCues.demo(wants: true)
        // The tab's own cue first; a tab without one gives the first cue.
        #expect(AniCues.dismissTarget(all, tab: .body)?.id == "measure-stale")
        #expect(AniCues.dismissTarget(all, tab: .today)?.id == "meeting-soon")
        #expect(AniCues.dismissTarget(AniCues.demo(wants: false), tab: .food)?.id == "budget-over")
        #expect(AniCues.dismissTarget([], tab: .food) == nil)
    }

    @Test func todaySnapshotForCues() {
        var last = TodayModel.Snapshot(); last.sleepMinutes = 300
        var other = TodayModel.Snapshot(); other.sleepMinutes = 480
        // On today the day shown; on another pill the last today seen.
        #expect(AniCues.today(offset: 0, shown: other, last: last).sleepMinutes == 480)
        #expect(AniCues.today(offset: -1, shown: other, last: last).sleepMinutes == 300)
        #expect(AniCues.today(offset: 1, shown: other, last: nil).sleepMinutes == nil)
    }

    @Test func mood() {
        #expect(AniMood.from(sleepMinutes: 432) == .bright)
        #expect(AniMood.from(sleepMinutes: 340) == .sleepy)
        #expect(AniMood.from(sleepMinutes: 390) == .fine)
        #expect(AniMood.from(sleepMinutes: nil) == .fine)
        #expect(Words.aniState(432) == "Бодрая · спал 7 ч 12")
        #expect(Words.aniState(340) == "Сонная · спал 5 ч 40")
        #expect(Words.aniState(390) == "В порядке · спал 6 ч 30")
        #expect(Words.aniState(nil) == "В порядке")
    }
}
