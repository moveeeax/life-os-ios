import Foundation
import Testing
@testable import LifeOS

@MainActor struct GithubTests {
    @Test func repoDecodes() throws {
        let list = try Wire.decode([GithubRepo].self, from: Data("""
        {"data": [{"full_name": "me/tool", "owner": "me", "name": "tool", "visibility": "public", "fork": false,
          "archived": false, "description": "", "topics": ["cli"], "license": null, "stars": 0,
          "pushed_at": "2026-11-03T10:00:00Z", "default_branch": "main", "open_issues": 1, "open_prs": 0,
          "open_alerts": 0, "checks": "none", "has_readme": false,
          "attention": [{"rule": "issues", "detail": "1 open issue"},
                        {"rule": "hygiene", "detail": "no description, no license, no README"}],
          "muted": [], "tasks": {"issues": "t-1"}, "synced_at": "2026-11-09T06:00:00Z"}],
         "total": 1, "owners": ["me"], "counts": {"attention": 1, "all": 1, "archived": 0}, "limit": 200, "offset": 0}
        """.utf8))
        let r = list[0]
        #expect(r.id == "me/tool")
        #expect(r.tasks?["issues"] == "t-1")
        #expect(GithubModel.detail("issues", r) == "1 открытый issue")
        #expect(GithubModel.detail("hygiene", r) == "нет описания, лицензии, README")
        #expect(GithubModel.line(r, today: "2026-11-09") == "пуш 3 нояб.")
    }

    @Test func words() {
        let r = GithubModel.demoRepos[0]
        #expect(GithubModel.detail("checks", r) == "падают на main")
        #expect(GithubModel.detail("prs", r) == "1 открытый PR")
        #expect(GithubModel.line(r, today: "2026-11-09") == "★ 14 · MIT · пуш 3 нояб.")
        #expect(GithubModel.ruleTitle("stale") == "Заброшен")
    }

    @Test func demoMenu() {
        let m = GithubModel(demo: true)
        #expect(m.attention.map(\.name) == ["terraform-aws-eks", "k8s-pdb-guard"])
        #expect(m.menuNote == "2 репозитория требуют внимания")
    }
}
