import Foundation
import Testing
@testable import LifeOS

// The parse jobs as life-os-cpp/docs/openapi.yaml gives them (POST
// food/parse answers 202 {data: {id, status}}; GET food/parse/{id} the job).

let queuedJSON = Data(#"{"data": {"id": "j1", "status": "queued"}}"#.utf8)

let runningJSON = Data("""
{"data": {"id": "j1", "status": "running", "text": "кофе", "meal": "snack", "date": "2026-11-09",
  "result": null, "error": null, "model": null, "prompt_tokens": null, "completion_tokens": null,
  "created_at": "2026-11-09T10:00:00Z", "finished_at": null}}
""".utf8)

let doneFoodJSON = Data("""
{"data": {"id": "j1", "status": "done", "text": "кофе", "meal": "snack", "date": "2026-11-09",
  "result": [{"name": "Капучино", "grams": 250, "kcal": 120, "protein_g": 6, "fat_g": 5, "carbs_g": 10,
              "item_id": null, "estimated": true, "note": ""}],
  "error": null, "model": "m", "prompt_tokens": 10, "completion_tokens": 20,
  "created_at": "2026-11-09T10:00:00Z", "finished_at": "2026-11-09T10:00:03Z"}}
""".utf8)

@MainActor
struct ParseTests {
    @Test func setLine() {
        let s = Parse.set("присед 80 на 8")
        #expect(s?.name == "присед"); #expect(s?.kg == 80); #expect(s?.reps == 8)
        #expect(Parse.set("присед 80 x 8")?.reps == 8)
        #expect(Parse.set("присед 82,5×8")?.kg == 82.5)
        #expect(Parse.set("вчера 3 подхода по") == nil)
        #expect(Parse.set("присед 80 кг на 8")?.kg == 80)
        #expect(Parse.set("жим 60кг x 10 раз")?.reps == 10)
        #expect(Parse.set("тяга 100 на 5 повторов")?.name == "тяга")
    }

    @Test func water() {
        #expect(Parse.water("стакан") == 250)
        #expect(Parse.water("2 стакана") == 500)
        #expect(Parse.water("300") == 300)
        #expect(Parse.water("300 мл") == 300)
        #expect(Parse.water("3") == 750)
        #expect(Parse.water("литр") == 1000)
        #expect(Parse.water("пол-литра") == 500)
        #expect(Parse.water("1,5 литра") == 1500)
        #expect(Parse.water("привет") == nil)
        #expect(Parse.water("полтора литра") == 1500)
        #expect(Parse.water("полтора стакана") == 375)
        #expect(Parse.water("0,5") == 500)
        #expect(Parse.water("1,5") == 1500)
        #expect(Parse.water("1,5л") == 1500)
        #expect(Parse.water("стакан 300 мл") == 300)
    }

    @Test func measure() {
        #expect(Parse.measure("талия 84") == ["waist_cm": 84])
        #expect(Parse.measure("талия 84 грудь 102") == ["waist_cm": 84, "chest_cm": 102])
        #expect(Parse.measure("бедра 98, бедро 57,5") == ["hips_cm": 98, "thigh_cm": 57.5])
        #expect(Parse.measure("шея 38 рука 35") == ["neck_cm": 38, "arm_cm": 35])
        #expect(Parse.measure("привет") == nil)
    }

    @Test func pollsUntilDone() async throws {
        var n = 0
        let p = Parse(call: { m, path, _, _ in
            if m == "POST" { return queuedJSON }
            n += 1; return n < 3 ? runningJSON : doneFoodJSON
        }, poll: .milliseconds(1))
        let lines = try await p.food("кофе", meal: "snack", date: "2026-11-09")
        #expect(lines.count == 1); #expect(n == 3)
        #expect(lines.first?.proteinG == 6)
    }

    @Test func sendsTheFields() async throws {
        var sent: [(String, String, [String: String], [String: Any])] = []
        let p = Parse(call: { m, path, q, body in
            let json = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            sent.append((m, path, q, json))
            return m == "POST" ? queuedJSON : doneFoodJSON
        }, poll: .milliseconds(1))
        _ = try await p.food("кофе", meal: "snack", date: "2026-11-09")
        #expect(sent[0].0 == "POST"); #expect(sent[0].1 == "food/parse")
        #expect(sent[0].3["text"] as? String == "кофе")
        #expect(sent[0].3["meal"] as? String == "snack")
        #expect(sent[0].3["date"] as? String == "2026-11-09")
        #expect(sent[1].0 == "GET"); #expect(sent[1].1 == "food/parse/j1")
    }

    @Test func failedJob() async {
        let failed = Data(#"{"data": {"id": "j1", "status": "failed", "result": null, "error": "not_configured"}}"#.utf8)
        let p = Parse(call: { m, _, _, _ in m == "POST" ? queuedJSON : failed }, poll: .milliseconds(1))
        await #expect(throws: Parse.Failure.failed("not_configured")) {
            try await p.food("кофе", meal: "snack", date: "2026-11-09")
        }
    }

    @Test func timesOut() async {
        let p = Parse(call: { m, _, _, _ in m == "POST" ? queuedJSON : runningJSON },
                      poll: .milliseconds(1), deadline: .milliseconds(20))
        await #expect(throws: Parse.Failure.timeout) { try await p.food("кофе", meal: "snack", date: "2026-11-09") }
    }

    @Test func busy() async {
        let p = Parse(call: { _, _, _, _ in throw LifeOS.Failure.api(status: 429, code: "too_many_parses", message: "") })
        await #expect(throws: Parse.Failure.busy) { try await p.money("такси 1600", date: "2026-11-09") }
    }

    @Test func oneFailingDoesNotDropTheOthers() async {
        let p = Parse(call: { m, path, _, _ in
            // A server before the unified parse.
            if path == "parse" { throw LifeOS.Failure.api(status: 404, code: "not_found", message: "") }
            if path.hasPrefix("money") { throw LifeOS.Failure.api(status: 429, code: "too_many_parses", message: "") }
            if path.hasPrefix("tasks") { return m == "POST" ? queuedJSON : runningJSON }
            return m == "POST" ? queuedJSON : doneFoodJSON
        }, poll: .milliseconds(1), deadline: .milliseconds(30))
        let all = await p.all("кофе", meal: "snack", date: "2026-11-09")
        #expect(all.food.count == 1)
        #expect(all.money == nil)
        #expect(all.tasks == nil)
        #expect(all.problems.count == 2)
    }

    @Test func failureWords() {
        let f = Words.parseFailure(.set, text: "вчера 3 подхода по")
        #expect(f.title == "Не понял, что записать")
        #expect(f.hint == "Похоже на подходы, но нет упражнения и веса. Допиши «присед 80 на 8» или выбери тип выше.")
    }

    /// "Сам пойму" is one unified job; its rows come per kind with the module
    /// jobs that accept them, and a job that says `apply` teaches the device
    /// that the server applies parses itself.
    @Test func unifiedParse() async {
        Parse.applies = false
        let done = Data("""
        {"data": {"id": "u1", "status": "done", "text": "кофе 1200, вода 300", "meal": "lunch", "date": "2026-11-10",
          "apply": false, "account_id": null, "applied": null, "error": null, "model": "m",
          "prompt_tokens": 1, "completion_tokens": 1, "created_at": "x", "finished_at": "y",
          "result": {"food": [], "money": [{"type": "expense", "date": "2026-11-10", "time": null, "account_id": null,
            "amount": 1200, "merchant": "", "name": "Кофе", "category_id": null, "receipt_amount": null,
            "receipt_currency": null, "fx_note": null, "note": null, "confidence": 0.9}],
            "tasks": [], "water": {"ml": 300}, "jobs": {"food": null, "money": "m1", "tasks": null}, "errors": {}}}}
        """.utf8)
        var paths: [String] = []
        let p = Parse(call: { m, path, _, _ in
            paths.append("\(m) \(path)")
            return m == "POST" ? queuedJSON : done
        }, poll: .milliseconds(1))
        let all = await p.all("кофе 1200, вода 300", meal: "lunch", date: "2026-11-10")
        #expect(paths == ["POST parse", "GET parse/j1"])
        #expect(all.money?.id == "m1")
        #expect(all.money?.lines.first?.amount == 1200)
        #expect(all.tasks == nil)
        #expect(all.water == 300)
        #expect(!all.failed)
        #expect(Parse.applies)
        Parse.applies = false
    }

    @Test func unifiedOffline() async {
        let p = Parse(call: { _, _, _, _ in throw LifeOS.Failure.transport(URLError(.notConnectedToInternet)) })
        let all = await p.all("кофе", meal: "snack", date: "2026-11-10")
        #expect(all.failed && all.offline)
    }

    /// Without network the phrase waits as a parse that applies itself.
    @Test func queuedParses() throws {
        let auto = try #require(SheetModel.queued("кофе 1200", kind: .auto, date: "2026-11-10", meal: "lunch",
                                                  foodDate: "2026-11-10", account: "a1"))
        #expect(auto.method == "POST" && auto.path == "parse")
        let body = try #require(try JSONSerialization.jsonObject(with: auto.body ?? Data()) as? [String: Any])
        #expect(body["apply"] as? Bool == true)
        #expect(body["account_id"] as? String == "a1")
        #expect(body["meal"] as? String == "lunch")
        let spend = try #require(SheetModel.queued("такси 1600", kind: .spend, date: "2026-11-10", meal: "lunch",
                                                   foodDate: "2026-11-10", account: nil))
        #expect(spend.path == "money/parse" && spend.query["tz"] != nil)
        #expect(SheetModel.queued("стакан", kind: .water, date: "d", meal: "m", foodDate: "d", account: nil) == nil)
        #expect(SheetModel.queued("x", kind: .task, date: "d", meal: "m", foodDate: "d", account: nil)?.path == "tasks/parse")
    }
}
