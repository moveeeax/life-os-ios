import Foundation
import Testing
@testable import LifeOS

@MainActor struct ProjectsTests {
    @Test func projectDecodes() throws {
        let list = try Wire.decode([ProjectItem].self, from: Data("""
        {"data": [{"id": "c", "kind": "course", "name": "AWS SAA", "code": "aws-saa", "description": "",
          "link": "https://udemy.example/x", "status": "active", "platform": "Udemy", "starts_on": "2026-09-01",
          "ends_on": "2026-11-01", "certificate": null, "position": 0, "deadline": null, "priority": null,
          "progress": 64, "open": 4, "done": 7, "next": {"id": "t", "title": "VPC", "due": null},
          "created_at": "x", "updated_at": "x"},
         {"id": "p", "kind": "project", "name": "Сайт", "code": null, "description": null, "link": null,
          "status": "paused", "platform": null, "starts_on": null, "ends_on": null, "certificate": null,
          "position": 1, "deadline": "2026-12-01", "priority": "p1", "progress": null, "open": 0, "done": 0,
          "next": null, "created_at": "x", "updated_at": "x"}]}
        """.utf8))
        #expect(list[0].course)
        #expect(list[0].next?.title == "VPC")
        #expect(ProjectsModel.note(list[0], today: "2026-11-09") == "Udemy · 7 из 11 · срок прошел 1 нояб.")
        #expect(ProjectsModel.note(list[1], today: "2026-11-09") == "важно · срок 1 дек.")
    }

    @Test func orderAndStatus() {
        var items = ProjectsModel.demoItems
        #expect(ProjectsModel.ordered(items.filter(\.course), by: ["active", "planned", "done"]).map(\.id) == ["c1", "c2"])
        ProjectsModel.apply([.projectStatus(id: "p1", status: "paused")], to: &items)
        let projects = ProjectsModel.ordered(items.filter { !$0.course }, by: ProjectsModel.projectStatuses)
        #expect(projects.map(\.id) == ["p2", "p1"])
    }

    @Test func stepsOverlay() {
        var list = ProjectsModel.demoSteps["c1"]!
        ProjectsModel.apply([.taskStatus(id: "cs1", done: true),
                             .projectStep(project: "c1", tempId: "n", title: "Модуль 10", area: "growth"),
                             .projectStep(project: "c1", tempId: "n", title: "Модуль 10", area: "growth"),
                             .projectStep(project: "p1", tempId: "m", title: "чужой", area: "projects")],
                            project: "c1", to: &list)
        #expect(list.first { $0.id == "cs1" }?.done == true)
        #expect(list.filter { $0.id == "n" }.map(\.area) == ["growth"])
        #expect(!list.contains { $0.id == "m" })
    }

    @Test func words() {
        #expect(ProjectsModel.statusTitle("paused") == "На паузе")
        #expect(ProjectsModel.topicTitle("knowledge") == "База знаний")
        #expect(NotesScreen.topicTitle("book") == "Книги")
    }
}
