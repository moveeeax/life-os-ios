import Foundation
import Testing
@testable import LifeOS

// The month of 9 November 2026 as GET money/reports/period, money/categories,
// money/accounts and money/transactions give it (life-os-cpp/docs/openapi.yaml).

private let fixtureReport = Data("""
{"data": {
  "period": {"kind": "month", "from": "2026-11-01", "to": "2026-11-30"},
  "blocks": [
    {"currency": "USD", "income": 1200, "expense": 240, "net": 960, "fixed_expense": 0, "fixed_share": 0,
     "avg_daily": 26.7, "projection": 800, "prev_expense": 310, "median3_expense": 300,
     "categories": [
       {"category_id": "c-subs", "spent": 24, "budget": null, "budget_share": null},
       {"category_id": "c-tech", "spent": 216, "budget": null, "budget_share": null}
     ]},
    {"currency": "KZT", "income": 984120, "expense": 186400, "net": 797720, "fixed_expense": 80000,
     "fixed_share": 0.43, "avg_daily": 20711, "projection": 621333, "prev_expense": 640000,
     "median3_expense": 610000,
     "categories": [
       {"category_id": "c-food", "spent": 61200, "budget": 90000, "budget_share": 0.68},
       {"category_id": "c-cafe", "spent": 23800, "budget": 20000, "budget_share": 1.19},
       {"category_id": "c-trans", "spent": 9600, "budget": 15000, "budget_share": 0.64},
       {"category_id": "c-home", "spent": 80000, "budget": 80000, "budget_share": 1},
       {"category_id": "c-health", "spent": 11800, "budget": null, "budget_share": null},
       {"category_id": "c-gifts", "spent": 0, "budget": null, "budget_share": null}
     ]}
  ],
  "recurring": [], "new_merchants": []
}}
""".utf8)

private func category(_ id: String, _ name: String, _ kind: String = "expense",
                      _ budget: String = "null", _ currency: String = "null") -> String {
    """
    {"id": "\(id)", "name": "\(name)", "kind": "\(kind)", "flexibility": "variable",
     "budget_max": \(budget), "budget_currency": \(currency), "archived": false, "position": 0,
     "created_at": "2026-10-01T10:00:00Z", "updated_at": "2026-10-01T10:00:00Z"}
    """
}

private let fixtureCategories = Data("""
{"data": [
  \(category("c-food", "Еда", "expense", "90000", "\"KZT\"")),
  \(category("c-cafe", "Кафе", "expense", "20000", "\"KZT\"")),
  \(category("c-trans", "Транспорт", "expense", "15000", "\"KZT\"")),
  \(category("c-home", "Жилье", "expense", "80000", "\"KZT\"")),
  \(category("c-health", "Здоровье")),
  \(category("c-gifts", "Подарки")),
  \(category("c-subs", "Подписки")),
  \(category("c-tech", "Техника")),
  \(category("c-salary", "Зарплата", "income", "500000", "\"KZT\""))
]}
""".utf8)

private let fixtureAccounts = Data("""
{"data": [
  {"id": "a-kaspi", "name": "Kaspi Gold", "bank": "Kaspi", "kind": "card", "currency": "KZT", "last4": "1234",
   "opening_balance": 0, "opening_date": null, "archived": false, "position": 0, "balance": 412300,
   "last_activity": "2026-11-09", "created_at": "2026-10-01T10:00:00Z", "updated_at": "2026-10-01T10:00:00Z"},
  {"id": "a-freedom", "name": "Freedom USD", "bank": "Freedom", "kind": "card", "currency": "USD", "last4": "",
   "opening_balance": 0, "opening_date": null, "archived": false, "position": 1, "balance": 1840,
   "last_activity": null, "created_at": "2026-10-01T10:00:00Z", "updated_at": "2026-10-01T10:00:00Z"}
]}
""".utf8)

private let fixtureBalances = Data("""
{"data": [
  {"currency": "KZT", "total": 412300, "accounts": [
    {"id": "a-kaspi", "name": "Kaspi Gold", "bank": "Kaspi", "kind": "card", "currency": "KZT", "last4": "1234",
     "opening_balance": 0, "opening_date": null, "archived": false, "position": 0, "balance": 412300,
     "last_activity": "2026-11-09", "created_at": "2026-10-01T10:00:00Z", "updated_at": "2026-10-01T10:00:00Z"}
  ]}
]}
""".utf8)

private func tx(_ id: String, _ type: String, _ date: String, _ time: String?, _ account: String,
                _ currency: String, _ amount: Double, _ category: String?, merchant: String = "",
                name: String = "", status: String = "posted") -> String {
    """
    {"id": "\(id)", "type": "\(type)", "date": "\(date)", "time": \(time.map { "\"\($0)\"" } ?? "null"),
     "account_id": "\(account)", "currency": "\(currency)", "amount": \(amount),
     "category_id": \(category.map { "\"\($0)\"" } ?? "null"), "merchant": "\(merchant)", "merchant_key": "",
     "name": "\(name)", "receipt_amount": null, "receipt_currency": null, "fx_note": "", "adjusts_id": null,
     "trip": "", "note": "", "source": "manual", "status": "\(status)", "external_id": null,
     "final_amount": \(amount), "adjustments": [],
     "created_at": "2026-11-09T10:00:00Z", "updated_at": "2026-11-09T10:00:00Z"}
    """
}

private let fixtureTransactions = Data("""
{"data": [
  \(tx("t1", "expense", "2026-11-09", "13:20", "a-kaspi", "KZT", 2400, "c-cafe", merchant: "Coffee Boom", name: "Капучино, сырник")),
  \(tx("t2", "income", "2026-11-09", "11:00", "a-kaspi", "KZT", 4120, nil, name: "Кэшбэк Kaspi")),
  \(tx("t3", "expense", "2026-11-09", "09:05", "a-kaspi", "KZT", 6000, "c-trans", name: "Яндекс Go")),
  \(tx("t4", "expense", "2026-11-08", "20:10", "a-kaspi", "KZT", 9900, "c-food", name: "Magnum")),
  \(tx("t5", "expense", "2026-11-08", "18:00", "a-kaspi", "KZT", 3000, "c-cafe", name: "Кофе")),
  \(tx("t6", "expense", "2026-11-08", nil, "a-freedom", "USD", 24, "c-subs", name: "iCloud+")),
  \(tx("t7", "fx_adjustment", "2026-11-08", nil, "a-freedom", "USD", 1.5, nil, name: "Курс банка")),
  \(tx("t8", "income", "2026-11-05", nil, "a-kaspi", "KZT", 980000, "c-salary", name: "Зарплата")),
  \(tx("t9", "expense", "2026-11-03", nil, "a-kaspi", "KZT", 80000, "c-home", name: "Аренда"))
], "total": 9, "limit": 200, "offset": 0}
""".utf8)

private let report = try! Wire.decode(MoneyReport.self, from: fixtureReport)
private let cats = try! Wire.decode([MoneyCategory].self, from: fixtureCategories)
private let accounts = try! Wire.decode([MoneyAccount].self, from: fixtureAccounts)
private let txs = try! Wire.decode([MoneyTransaction].self, from: fixtureTransactions)
private let txToday = txs[0]

@MainActor struct MoneyTests {
    @Test func totalsPerCurrency() {   // Review Focus 2
        let r = try! Wire.decode(MoneyReport.self, from: fixtureReport)   // KZT expense 186400, USD expense 240
        let cats = try! Wire.decode([MoneyCategory].self, from: fixtureCategories)  // бюджеты только в KZT: 90000+20000+15000+80000, USD без бюджета
        let t = MoneyModel.totals(r, cats)
        #expect(t.map(\.currency) == ["KZT", "USD"])
        #expect(t[0].budget == 205_000)
        #expect(t[1].budget == nil)
        #expect(t[0].expense == 186_400)
        #expect(t[0].income == 984_120)
        #expect(t[1].income == 1200)
    }

    @Test func categoriesSortedAndNamed() {
        let c = MoneyModel.categories(report, cats)
        #expect(c.first?.title == "Жилье")
        #expect(c.allSatisfy { $0.spent > 0 })
        // Each currency's own lines, its biggest first; tenge (the bigger
        // month) before dollars.
        #expect(c.map(\.title) == ["Жилье", "Еда", "Кафе", "Здоровье", "Транспорт", "Техника", "Подписки"])
        #expect(c.first { $0.title == "Кафе" }?.budget == 20_000)
        #expect(c.first { $0.title == "Подписки" }?.currency == "USD")
    }

    @Test func budgetsOnlyWithBudget() {
        let b = MoneyModel.budgets(report, cats)
        #expect(b.map(\.title) == ["Жилье", "Еда", "Кафе", "Транспорт"])
    }

    @Test func todayLine() {
        let line = MoneyModel.todayLine(txs, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(line == "Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $")
    }

    @Test func todayLineQuiet() {
        #expect(MoneyModel.todayLine([], today: "2026-11-09", yesterday: "2026-11-08") == nil)
        let line = MoneyModel.todayLine(txs, today: "2026-11-10", yesterday: "2026-11-09")
        #expect(line == "Сегодня трат нет · вчера 8 400 ₸")
    }

    @Test func pendingRowsWaitOutsideTheLine() {
        let pending = try! Wire.decode([MoneyTransaction].self, from: Data("""
        {"data": [\(tx("p1", "expense", "2026-11-09", "15:00", "a-kaspi", "KZT", 5000, "c-cafe",
                       name: "Ресторан", status: "pending"))]}
        """.utf8))
        // Only posted spending counts in the line.
        #expect(MoneyModel.todayLine(txs + pending, today: "2026-11-09", yesterday: "2026-11-08")
            == "Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $")
        #expect(MoneyModel.todayLine(pending, today: "2026-11-09", yesterday: "2026-11-08") == nil)
        let row = MoneyModel.row(pending[0], cats: cats, accounts: accounts, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(row.subtitle == "Ресторан · ждет")
        #expect(MoneyModel.row(txToday, cats: cats, accounts: accounts, today: "2026-11-09",
                               yesterday: "2026-11-08").subtitle == "Coffee Boom")
    }

    @Test func rowWords() {
        let row = MoneyModel.row(txToday, cats: cats, accounts: accounts, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(row.leading == "13:20")
        #expect(row.title == "Кафе · Kaspi Gold")
        #expect(row.value == "2 400 ₸")
        #expect(row.subtitle == "Coffee Boom")
        #expect(!row.income)
    }

    @Test func rowWordsOtherDays() {
        let early = MoneyModel.row(txs[2], cats: cats, accounts: accounts, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(early.leading == "9:05")
        #expect(early.subtitle == "Яндекс Go")
        let y = MoneyModel.row(txs[5], cats: cats, accounts: accounts, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(y.leading == "вчера")
        #expect(y.value == "24 $")
        let salary = MoneyModel.row(txs[7], cats: cats, accounts: accounts, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(salary.leading == "5 нояб.")
        #expect(salary.value == "+980 000 ₸")
        #expect(salary.income)
        let cashback = MoneyModel.row(txs[1], cats: cats, accounts: accounts, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(cashback.title == "Без категории · Kaspi Gold")
    }

    @Test func balancesDecode() {
        let b = try! Wire.decode([MoneyBalances].self, from: fixtureBalances)
        #expect(b.count == 1)
        #expect(b[0].total == 412_300)
        #expect(b[0].accounts.first?.bank == "Kaspi")
        let shown = MoneyModel.balances(b)
        #expect(shown[0].accounts.first?.balance == "412 300 ₸")
        #expect(shown[0].accounts.first?.title == "Kaspi Gold")
    }

    @Test func amountsToTheSmallestUnit() {
        #expect(MoneyModel.money(0.01, "BTC") == "0,01 BTC")
        #expect(MoneyModel.money(0.00042, "BTC", decimals: 8) == "0,00042 BTC")
        #expect(MoneyModel.money(58.83, "EUR") == "58,83 €")
        #expect(MoneyModel.money(58.8, "EUR") == "58,80 €")
        #expect(MoneyModel.money(412_300, "KZT") == "412 300 ₸")
    }

    @Test func accountsByDollarsEmptiesApart() {
        func acc(_ id: String, _ cur: String, _ bal: Double) -> MoneyAccount {
            .init(id: id, name: id, bank: "", kind: "card", currency: cur, balance: bal, archived: false)
        }
        let groups = MoneyModel.balances([
            .init(currency: "KZT", total: 100_000, accounts: [acc("kzt", "KZT", 100_000), acc("kzt0", "KZT", 0)]),
            .init(currency: "BTC", total: 0.01, accounts: [acc("btc", "BTC", 0.01)]),
            .init(currency: "GBP", total: 0, accounts: [acc("gbp", "GBP", 0)]),
            .init(currency: "UZS", total: 15_000, accounts: [acc("uzs", "UZS", 15_000)]),
        ], perUsd: ["KZT": 500, "BTC": 0.00001, "GBP": 0.78])
        // 0,01 BTC is 1 000 $, 100 000 ₸ is 200 $; UZS has no rate and goes last.
        #expect(MoneyModel.ordered(groups).filter { !$0.empty }.map(\.id) == ["btc", "kzt", "uzs"])
        #expect(groups.first { $0.currency == "BTC" }?.shown == "0,01")
        #expect(groups.first { $0.currency == "GBP" }?.held.isEmpty == true)
        #expect(MoneyModel.ordered(groups).filter(\.empty).map(\.id).sorted() == ["gbp", "kzt0"])
    }

    @Test func demoMatchesDesign() {
        let d = MoneyModel.Snapshot.demo
        #expect(d.totals.map(\.currency) == ["KZT", "USD"])
        #expect(d.totals[0].budget == 300_000)
        #expect(d.categories.count == 6)
        #expect(d.budgets.count == 5)
        #expect(d.recent.count == 3)
        #expect(d.balances.map(\.currency) == ["USD", "KZT", "EUR", "BTC"])
        #expect(!d.empty)
        #expect(d.monthIn == "ноябре")
    }
}
