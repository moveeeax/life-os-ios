import Foundation
import SwiftUI
import Testing
@testable import LifeOS

// The server as the sheet sees it, after life-os-cpp/docs/openapi.yaml: the
// three parse jobs, food/entries/batch, money/parse/{id}/accept, the confirm
// of a pending row, tasks/parse/{id}/accept, fitness/measurements and the
// deletes behind "Отменить". Every call is written down.

@MainActor
final class FakeAPI {
    struct Sent {
        let method: String
        let path: String
        let query: [String: String]
        let json: Any?
    }

    private(set) var sent: [Sent] = []
    var tasks: String = "[]"
    /// The account the money parse names (null for none).
    var moneyAccount: String? = "a1"
    /// The receipt's own total, when the money parse gives one.
    var receipt: (amount: Double, currency: String)?
    /// POST money/transactions/{id}/confirm answers 500.
    var failConfirm = false
    /// DELETE answers 500.
    var failDelete = false
    /// POST tasks/parse/{id}/accept answers 400.
    var failTaskAccept = false
    /// Each GET of a parse job waits this long.
    var delay: Duration = .zero

    var paths: [String] { sent.map { "\($0.method) \($0.path)" } }

    func json(_ path: String) -> [String: Any]? {
        sent.last { $0.path == path }?.json as? [String: Any]
    }

    func call(_ m: String, _ path: String, _ q: [String: String], _ body: Data?) async throws -> Data {
        sent.append(Sent(method: m, path: path, query: q,
                         json: body.flatMap { try? JSONSerialization.jsonObject(with: $0) }))
        if m == "GET" && delay > .zero { try await Task.sleep(for: delay) }
        if failConfirm && path.hasSuffix("/confirm") || failDelete && m == "DELETE" {
            throw LifeOS.Failure.api(status: 500, code: "internal_error", message: "")
        }
        if failTaskAccept && path.hasSuffix("/accept") && path.hasPrefix("tasks") {
            throw LifeOS.Failure.api(status: 400, code: "invalid_body", message: "")
        }
        switch (m, path) {
        // A server before the unified parse: "Сам пойму" runs the three.
        case ("POST", "parse"): throw LifeOS.Failure.api(status: 404, code: "not_found", message: "")
        case ("POST", "food/parse"): return Data(#"{"data": {"id": "f1", "status": "queued"}}"#.utf8)
        case ("POST", "money/parse"): return Data(#"{"data": {"id": "m1", "status": "queued"}}"#.utf8)
        case ("POST", "tasks/parse"): return Data(#"{"data": {"id": "t1", "status": "queued"}}"#.utf8)
        case ("GET", "food/parse/f1"):
            return Data("""
            {"data": {"id": "f1", "status": "done", "error": null, "result": [
              {"name": "капучино, сырник", "grams": 300, "kcal": 420, "protein_g": 22, "fat_g": 18, "carbs_g": 40,
               "item_id": null, "estimated": true, "note": ""}]}}
            """.utf8)
        case ("GET", "money/parse/m1"):
            return Data("""
            {"data": {"id": "m1", "kind": "text", "status": "done", "error": null, "result": [
              {"type": "expense", "date": "2026-11-09", "time": "13:20",
               "account_id": \(moneyAccount.map { "\"\($0)\"" } ?? "null"), "amount": 2400,
               "merchant": "Кафе", "name": "кофе с сырником", "category_id": "c1",
               "receipt_amount": \(receipt.map { "\($0.amount)" } ?? "null"),
               "receipt_currency": \(receipt.map { "\"\($0.currency)\"" } ?? "null"),
               "fx_note": "", "confidence": 0.9, "note": ""}]}}
            """.utf8)
        case ("GET", "tasks/parse/t1"):
            return Data(#"{"data": {"id": "t1", "status": "done", "error": null, "result": \#(tasks)}}"#.utf8)
        case ("POST", "food/entries/batch"):
            return Data(#"{"data": [{"id": "e1"}], "count": 1}"#.utf8)
        case ("POST", "money/parse/m1/accept"):
            return Data(#"{"data": [{"id": "tx1"}], "count": 1}"#.utf8)
        case ("POST", "tasks/parse/t1/accept"):
            return Data(#"{"data": [{"id": "k1"}], "count": 1}"#.utf8)
        case ("POST", "fitness/measurements"):
            return Data(#"{"data": {"id": "tape1"}}"#.utf8)
        default:
            return Data(#"{"data": {"id": "x", "message": "ok"}}"#.utf8)
        }
    }

    var parse: Parse { Parse(call: call, poll: .milliseconds(1)) }
}

/// The food and money parses give a line each; tasks give none.
@MainActor func fakeFoodAndMoney(_ m: String, _ path: String, _ q: [String: String], _ body: Data?) async throws -> Data {
    try await FakeAPI().call(m, path, q, body)
}

/// A shell whose money has accounts: a1 Kaspi (KZT card), cash (KZT), usd
/// (USD card), old (archived KZT card); category c1 Кафе.
@MainActor func shellWithAccounts() -> Shell {
    let shell = Shell()
    shell.money.use(accounts: [
        .init(id: "a1", name: "Kaspi", bank: "Kaspi", kind: "card", currency: "KZT", balance: 0, archived: false),
        .init(id: "cash", name: "Наличные", bank: "", kind: "cash", currency: "KZT", balance: 0, archived: false),
        .init(id: "usd", name: "Freedom USD", bank: "Freedom", kind: "card", currency: "USD", balance: 0, archived: false),
        .init(id: "old", name: "Старая", bank: "", kind: "card", currency: "KZT", balance: 0, archived: true),
    ], categories: [
        .init(id: "c1", name: "Кафе", kind: "expense", budgetMax: nil, budgetCurrency: nil, archived: false),
    ])
    return shell
}

@MainActor
struct SheetTests {
    @Test func autoShowsBothKinds() async {
        let shell = Shell()   // -demo is not needed: parse is replaced
        let m = SheetModel(kind: .auto, mode: .empty, shell: shell, parse: Parse(call: fakeFoodAndMoney, poll: .milliseconds(1)))
        m.text = "кофе с сырником 2400"
        await m.submit()
        #expect(m.mode == .parsed)
        #expect(m.rows.count == 2)
        #expect(m.rows.map(\.tint) == [Palette.money, Palette.food])
        #expect(m.saveTitle == "Записать обе")
    }

    @Test func nothingParsedIsError() async {
        let m = SheetModel(kind: .set, mode: .empty, shell: Shell(), parse: Parse())
        m.text = "вчера 3 подхода по"
        await m.submit()
        #expect(m.mode == .error)
        #expect(m.problem?.title == "Не понял, что записать")
        #expect(m.suggest == [.set, .task])
    }

    @Test func aChosenKindRunsOnlyItsParse() async {
        let api = FakeAPI()
        let m = SheetModel(kind: .food, mode: .empty, shell: Shell(), parse: api.parse, after: { _ in })
        m.text = "кофе с сырником"
        await m.submit()
        #expect(m.rows.count == 1)
        #expect(api.paths.allSatisfy { $0.contains("food/parse") })
    }

    @Test func savesBothAndUndoes() async {
        let api = FakeAPI()
        let m = SheetModel(kind: .auto, mode: .empty, shell: shellWithAccounts(), parse: api.parse, after: { _ in })
        m.text = "кофе с сырником 2400"
        await m.submit()
        await m.save()
        #expect(m.mode == .saved)
        #expect(m.saved?.title == "Записано: 2 записи")
        #expect(m.canUndo)

        let entries = api.json("food/entries/batch")?["entries"] as? [[String: Any]]
        #expect(entries?.count == 1)
        #expect(entries?.first?["name"] as? String == "капучино, сырник")
        #expect(entries?.first?["kcal"] as? Double == 420)
        let lines = api.json("money/parse/m1/accept")?["lines"] as? [[String: Any]]
        #expect(lines?.first?["account_id"] as? String == "a1")
        #expect(lines?.first?["category_id"] as? String == "c1")
        #expect(lines?.first?["amount"] as? Double == 2400)
        #expect(api.paths.contains("POST money/transactions/tx1/confirm"))

        await m.undo()
        #expect(api.paths.contains("DELETE food/entries/e1"))
        #expect(api.paths.contains("DELETE money/transactions/tx1"))
        #expect(m.mode == .empty)
        #expect(m.text.isEmpty)
    }

    @Test func aRowTurnedOffIsNotSaved() async {
        let api = FakeAPI()
        let m = SheetModel(kind: .auto, mode: .empty, shell: shellWithAccounts(), parse: api.parse, after: { _ in })
        m.text = "кофе с сырником 2400"
        await m.submit()
        m.toggle(m.rows[1].id)
        #expect(m.saveTitle == "Записать")
        await m.save()
        #expect(!api.paths.contains("POST food/entries/batch"))
        #expect(m.saved?.title == "Записано: 1 запись")
    }

    @Test func gramsScaleTheEntry() async {
        let api = FakeAPI()
        let m = SheetModel(kind: .food, mode: .empty, shell: Shell(), parse: api.parse, after: { _ in })
        m.text = "кофе с сырником"
        await m.submit()
        m.setGrams(150, for: m.rows[0].id)
        await m.save()
        let entry = (api.json("food/entries/batch")?["entries"] as? [[String: Any]])?.first
        #expect(entry?["grams"] as? Double == 150)
        #expect(entry?["kcal"] as? Double == 210)
    }

    @Test func taskAcceptAndUndo() async {
        let api = FakeAPI()
        api.tasks = #"[{"title": "Позвонить в банк", "area": "finance", "effort": "5min", "due": "2026-11-10"}]"#
        let m = SheetModel(kind: .task, mode: .empty, shell: Shell(), parse: api.parse, after: { _ in })
        m.text = "позвонить в банк завтра"
        await m.submit()
        #expect(m.rows.count == 1)
        await m.save()
        let lines = api.json("tasks/parse/t1/accept")?["lines"] as? [[String: Any]]
        #expect(lines?.first?["title"] as? String == "Позвонить в банк")
        #expect(lines?.first?["due"] as? String == "2026-11-10")
        await m.undo()
        #expect(api.paths.contains("DELETE tasks/items/k1"))
    }

    @Test func tapeIsWrittenAndUndone() async {
        let api = FakeAPI()
        let m = SheetModel(kind: .measure, mode: .empty, shell: Shell(), parse: api.parse, after: { _ in })
        m.text = "талия 84 грудь 102"
        await m.submit()
        #expect(m.mode == .parsed)
        await m.save()
        let body = api.json("fitness/measurements")
        #expect(body?["waist_cm"] as? Double == 84)
        #expect(body?["chest_cm"] as? Double == 102)
        #expect(body?["date"] as? String == Day.string())
        await m.undo()
        #expect(api.paths.contains("DELETE fitness/measurements/tape1"))
    }

    @Test func aSetNeedsAWorkout() async {
        let m = SheetModel(kind: .set, mode: .empty, shell: Shell(), parse: Parse())
        m.text = "присед 80 на 8"
        await m.submit()
        #expect(m.mode == .error)
        #expect(m.problem?.hint == "Нет начатой тренировки. Начни ее на вкладке Тело.")
    }

    @Test func waterIsLocal() async {
        let m = SheetModel(kind: .water, mode: .empty, shell: Shell(), parse: Parse())
        m.text = "2 стакана"
        await m.submit()
        #expect(m.mode == .parsed)
        #expect(m.rows.first?.value == "500 мл")
    }

    @Test func designStates() {
        let shell = Shell()
        let parsed = SheetModel.demo(.parsed, kind: .auto, shell: shell)
        #expect(parsed.rows.map(\.title) == ["Трата · Кафе · Kaspi", "Перекус · капучино, сырник"])
        #expect(parsed.rows.map(\.value) == ["2 400 ₸", "≈ 420 ккал"])
        let failed = SheetModel.demo(.error, kind: .set, shell: shell)
        #expect(failed.text == "вчера 3 подхода по")
        #expect(failed.problem?.hint == Words.parseFailure(.set, text: "").hint)
        let saved = SheetModel.demo(.saved, kind: .auto, shell: shell)
        #expect(saved.saved?.title == "Записано: 2 записи")
        #expect(saved.canUndo)
    }

    // MARK: Review fixes

    private static let accounts: [MoneyAccount] = [
        .init(id: "cash", name: "Наличные", bank: "", kind: "cash", currency: "KZT", balance: 0, archived: false),
        .init(id: "kaspi", name: "Kaspi", bank: "Kaspi", kind: "card", currency: "KZT", balance: 0, archived: false),
        .init(id: "usd", name: "Freedom USD", bank: "Freedom", kind: "card", currency: "USD", balance: 0, archived: false),
    ]

    private static func line(account: String? = nil, receipt: String? = nil, name: String = "кофе") -> MoneyParseLine {
        let json = """
        {"data": {"type": "expense", "date": "2026-11-09", "time": null,
          "account_id": \(account.map { "\"\($0)\"" } ?? "null"), "amount": 2400, "merchant": "",
          "name": "\(name)", "category_id": null, "receipt_amount": \(receipt == nil ? "null" : "5"),
          "receipt_currency": \(receipt.map { "\"\($0)\"" } ?? "null"), "fx_note": "по курсу 480",
          "confidence": 0.8, "note": "чек"}}
        """
        return try! Wire.decode(MoneyParseLine.self, from: Data(json.utf8))
    }

    @Test func theParsedAccountMustBeOpen() {
        let a = Self.accounts + [.init(id: "old", name: "Старая", bank: "", kind: "card", currency: "KZT",
                                       balance: 0, archived: true)]
        let open = a.filter { !$0.archived }
        #expect(SheetModel.parsedAccount(Self.line(account: "usd"), open: open)?.currency == "USD")
        #expect(SheetModel.parsedAccount(Self.line(account: "old"), open: open) == nil)
        #expect(SheetModel.parsedAccount(Self.line(account: "nope"), open: open) == nil)
        // The receipt's currency is the receipt's, not the amount's.
        #expect(SheetModel.parsedAccount(Self.line(receipt: "EUR"), open: open) == nil)
    }

    @Test func theMenuOffersAccountsByCurrency() {
        let a = Self.accounts
        #expect(SheetModel.choices("KZT", a).map(\.id) == ["kaspi", "cash"])
        #expect(SheetModel.choices("USD", a).map(\.id) == ["usd"])
        #expect(SheetModel.choices(nil, a).map(\.id) == ["kaspi", "usd", "cash"])
    }

    @Test func aNamedAccountKeepsItsCurrency() async {
        let api = FakeAPI()
        let m = SheetModel(kind: .spend, mode: .empty, shell: shellWithAccounts(), parse: api.parse, after: { _ in })
        m.text = "кофе 2400"
        await m.submit()
        let id = m.rows[0].id
        #expect(m.rows[0].value == "2 400 ₸")
        #expect(m.accounts(for: id).map(\.id) == ["a1", "cash"])
        m.setAccount("usd", for: id)          // another currency: refused
        #expect(m.rows[0].accountId == "a1")
        #expect(m.rows[0].value == "2 400 ₸")
        m.setAccount("cash", for: id)
        #expect(m.rows[0].accountId == "cash")
        #expect(m.rows[0].value == "2 400 ₸")
    }

    @Test func withoutANamedAccountTheSheetDoesNotGuess() async {
        let api = FakeAPI()
        api.moneyAccount = nil
        api.receipt = (5, "USD")
        let m = SheetModel(kind: .spend, mode: .empty, shell: shellWithAccounts(), parse: api.parse, after: { _ in })
        m.text = "кофе 2400"
        await m.submit()
        let id = m.rows[0].id
        // Tenge and dollar accounts are open: no account, no currency.
        #expect(m.rows[0].accountId == nil)
        #expect(m.rows[0].value == "2 400 счет?")
        #expect(m.rows[0].sub.contains("чек 5 $"))
        #expect(m.accounts(for: id).map(\.id) == ["a1", "usd", "cash"])
        await m.save()
        #expect(m.problem?.title == "Нет счета")
        #expect(!api.paths.contains("POST money/parse/m1/accept"))
        m.setAccount("usd", for: id)
        #expect(m.rows[0].value == "2 400 $")     // same number, the booking account's currency
        #expect(m.problem == nil)
    }

    @Test func oneCurrencyPreselectsTheAccount() {
        let kzt = Self.accounts.filter { $0.currency == "KZT" }
        #expect(SheetModel.preselected(Self.line(), open: kzt)?.id == "kaspi")    // the first card
        #expect(SheetModel.preselected(Self.line(), open: Self.accounts) == nil)
        #expect(SheetModel.preselected(Self.line(), open: []) == nil)
        // A named open account is taken whatever the currencies.
        #expect(SheetModel.preselected(Self.line(account: "usd"), open: Self.accounts)?.id == "usd")
    }

    @Test func anArchivedParsedAccountIsNone() async {
        let api = FakeAPI()
        api.moneyAccount = "old"
        let m = SheetModel(kind: .spend, mode: .empty, shell: shellWithAccounts(), parse: api.parse, after: { _ in })
        m.text = "кофе 2400"
        await m.submit()
        #expect(m.rows[0].accountId == nil)
        #expect(m.accounts(for: m.rows[0].id).count == 3)
    }

    @Test func aFailedPartSaysItWasNotWritten() async {
        let api = FakeAPI()
        api.tasks = #"[{"title": "Позвонить в банк", "area": "finance", "effort": null, "due": null}]"#
        api.failTaskAccept = true
        let m = SheetModel(kind: .auto, mode: .empty, shell: shellWithAccounts(), parse: api.parse, after: { _ in })
        m.text = "кофе с сырником 2400, позвонить в банк"
        await m.submit()
        #expect(m.rows.count == 3)
        await m.save()
        #expect(m.saved?.title == "Записано: 2 записи")
        #expect(m.saved?.sub.contains(" · не записано: ") == true)
    }

    @Test func theLedgerLineCarriesTheReceipt() {
        let j = SheetModel.ledgerLine(Self.line(receipt: "USD"), account: "kaspi", category: "c1", phrase: "кофе")
        #expect(j["amount"] as? Double == 2400)
        #expect(j["account_id"] as? String == "kaspi")
        #expect(j["receipt_amount"] as? Double == 5)
        #expect(j["receipt_currency"] as? String == "USD")
        #expect(j["fx_note"] as? String == "по курсу 480")
        #expect(j["note"] as? String == "чек")
        let long = SheetModel.ledgerLine(Self.line(name: ""), account: "kaspi", category: nil,
                                         phrase: String(repeating: "а", count: 300))
        #expect((long["name"] as? String)?.count == 200)
        #expect(long["receipt_currency"] == nil)
    }

    @Test func aFailedConfirmIsSaid() async {
        let api = FakeAPI()
        api.failConfirm = true
        let m = SheetModel(kind: .spend, mode: .empty, shell: shellWithAccounts(), parse: api.parse, after: { _ in })
        m.text = "кофе 2400"
        await m.submit()
        await m.save()
        #expect(m.mode == .saved)
        #expect(m.saved?.sub.contains("1 трата ждет подтверждения на сайте") == true)
    }

    @Test func aSecondSubmitWaitsForTheFirst() async {
        let api = FakeAPI()
        api.delay = .milliseconds(30)
        let m = SheetModel(kind: .food, mode: .empty, shell: Shell(), parse: api.parse, after: { _ in })
        m.text = "кофе с сырником"
        let first = Task { await m.submit() }
        while m.mode != .parsing { await Task.yield() }
        m.text = "другое"
        await m.submit()          // ignored: the first is still parsing
        m.choose(.spend)          // the kind changes, no new parse
        await first.value
        #expect(api.paths.filter { $0.hasPrefix("POST") }.count == 1)
        #expect(m.rows.count == 1)
        #expect(m.rows.first?.kind == .food)
    }

    @Test func aFailedUndoKeepsTheCard() async {
        let api = FakeAPI()
        let m = SheetModel(kind: .measure, mode: .empty, shell: Shell(), parse: api.parse, after: { _ in })
        m.text = "талия 84"
        await m.submit()
        await m.save()
        api.failDelete = true
        await m.undo()
        #expect(m.mode == .saved)
        #expect(m.saved?.title == "Отменено не все")
        #expect(m.canUndo)
    }
}
