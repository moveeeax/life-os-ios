import Foundation
import Testing
@testable import LifeOS

@MainActor
struct AniLevelTests {
    private let answer = Data("""
    {"data":{"level":2,"weakest":"food","started_on":"2026-08-17","through":"2026-11-14","scales":[
    {"id":"tasks","level":4,"points":733,"from":600,"to":900,"week":568,"debt":false},
    {"id":"body","level":6,"points":1310,"from":1250,"to":1650,"week":140,"debt":false},
    {"id":"food","level":3,"points":501,"from":350,"to":600,"week":117,"debt":true},
    {"id":"money","level":4,"points":800,"from":600,"to":900,"week":140,"debt":false}]}}
    """.utf8)

    @Test func theServersAnswerIsRead() throws {
        let wire = try Wire.decode(AniLevelWire.self, from: answer)
        #expect(wire.level == 2)
        #expect(wire.weakest == "food")
        #expect(wire.scales.count == 4)
        #expect(wire.scales[2].debt)
        #expect(wire.scales[1].to == 1650)
    }

    @Test func scalesAreListedLowestFirst() {
        #expect(AniLevelModel(demo: true).ordered.map(\.id) == ["body", "money", "food", "tasks"])
    }

    @Test func progressIsTheShareOfTheWayToTheNextLevel() {
        let s = AniLevelWire.Scale(id: "food", level: 3, points: 475, from: 350, to: 600, week: 0, debt: false)
        #expect(AniLevelModel.progress(s) == 0.5)
        let past = AniLevelWire.Scale(id: "food", level: 3, points: 700, from: 350, to: 600, week: 0, debt: false)
        #expect(AniLevelModel.progress(past) == 1)
    }

    @Test func whatIsLackingIsSaidInRussianNumbers() {
        func lacks(_ n: Int) -> String {
            AniLevelModel.lacks(.init(id: "body", level: 1, points: 100, from: 0, to: 100 + n, week: 0, debt: false))
        }
        #expect(lacks(1) == "ещё 1 очко")
        #expect(lacks(2) == "ещё 2 очка")
        #expect(lacks(5) == "ещё 5 очков")
        #expect(lacks(11) == "ещё 11 очков")
        #expect(lacks(21) == "ещё 21 очко")
        #expect(lacks(340) == "ещё 340 очков")
    }
}
