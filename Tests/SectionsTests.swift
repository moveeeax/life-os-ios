import Testing
@testable import LifeOS

/// The "Разделы" tab and Today's "Ждет тебя".
@MainActor
struct SectionsTests {
    @Test func everySectionButSettingsHasATile() {
        let tiled = Shell.groups.flatMap(\.places)
        #expect(tiled.count == Set(tiled).count)
        #expect(Set(tiled) == [.tasks, .goals, .projects, .notes, .learning, .github, .freelance, .travel, .medical])
    }

    @Test func nothingWaitingHidesTheBlock() {
        #expect(Shell.waiting(late: 0, repos: 0, medical: nil).isEmpty)
    }

    @Test func overdueTasksComeFirstAndAreMarkedLate() {
        let w = Shell.waiting(late: 2, repos: 1, medical: "Повторный прием: зубы, завтра")
        #expect(w.map(\.place) == [.tasks, .github, .medical])
        #expect(w[0].text == "2 задачи просрочены")
        #expect(w[0].late && !w[1].late && !w[2].late)
        #expect(w[1].text == "1 репозиторий требует внимания")
        #expect(w[2].text == "Повторный прием: зубы, завтра")
    }
}
