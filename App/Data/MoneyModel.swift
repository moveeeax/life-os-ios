import Foundation
import Observation

/// The Money screen: the month's spending and income per currency, its
/// categories and budgets, the latest rows, and the balances of the accounts.
/// Every currency keeps its own total; amounts are never added across them.
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET money/reports/period (the
/// month's blocks per currency with their categories), GET money/categories
/// (names, kinds, budgets), GET money/accounts (names for the rows), GET
/// money/reports/balances (accounts grouped by currency) and GET
/// money/transactions (the latest rows, the month's incomes, today and
/// yesterday).
@MainActor
@Observable
final class MoneyModel {
    /// One currency's month.
    struct Total: Equatable {
        let currency: String
        let expense: Double
        let income: Double
        /// The sum of the expense categories' budgets in this currency.
        let budget: Double?
    }

    /// A category's spending in one currency.
    struct Category: Identifiable, Equatable {
        let id: String
        let title: String
        let currency: String
        let spent: Double
        let budget: Double?
    }

    /// A row of the ledger, in words.
    struct Tx: Identifiable, Equatable {
        let id: String
        /// "13:20" today, "вчера", else "5 нояб.".
        let leading: String
        /// "Кафе · Kaspi Gold".
        let title: String
        /// The merchant, else the row's name; may be empty.
        let subtitle: String
        /// "2 400 ₸", "+980 000 ₸".
        let value: String
        let income: Bool
    }

    struct Acc: Identifiable, Equatable {
        let id: String
        let title: String
        let bank: String
        /// "412 300 ₸", "0,01 BTC".
        let balance: String
        var amount: Double = 1
        /// Its balance in US dollars at today's rate: only to order the
        /// accounts, never shown or added up. Nil without a rate.
        var usd: Double? = nil

        var empty: Bool { amount == 0 }
    }

    /// One currency's accounts and their total.
    struct Balance: Equatable {
        let currency: String
        let total: Double
        let accounts: [Acc]
        /// The total as the figure shows it: to the whole unit for fiat, to
        /// the smallest unit for crypto ("0,01").
        var shown: String = ""
        var usd: Double? = nil

        /// The accounts with money (or a debt) on them.
        var held: [Acc] { accounts.filter { !$0.empty } }
    }

    /// Everything the screen draws, for one month.
    struct Snapshot {
        /// "ноябрь".
        var monthName = ""
        /// Biggest spending first.
        var totals: [Total] = []
        /// "Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $".
        var todayLine: String?
        var categories: [Category] = []
        /// The latest five expenses.
        var recent: [Tx] = []
        /// The month's incomes, newest first.
        var incomes: [Tx] = []
        var balances: [Balance] = []
        var budgets: [Category] = []

        /// No spending in the month yet.
        var empty: Bool { totals.allSatisfy { $0.expense == 0 } }

        /// "ноябре", for "В ноябре трат пока нет": every month's name ends in
        /// a consonant, "ь" or "й", and takes "е".
        var monthIn: String {
            guard let last = monthName.last else { return monthName }
            return (last == "ь" || last == "й" ? String(monthName.dropLast()) : monthName) + "е"
        }
    }

    private(set) var phase: Phase = .loading
    private(set) var month = Snapshot()
    /// The accounts and categories as the server gave them, for the input
    /// sheet's menus and the account of a parsed line.
    private(set) var accounts: [MoneyAccount] = []
    private(set) var categoryList: [MoneyCategory] = []
    /// The rows of the month as served, by id, for their editing.
    private(set) var transactions: [String: MoneyTransaction] = [:]

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            month = .demo
            accounts = Self.demoAccounts
            categoryList = Self.demoCategories
            transactions = Self.demoTransactions
            phase = .shown
        }
    }

    /// Accounts and categories given by hand, without the network (tests
    /// and previews).
    func use(accounts: [MoneyAccount], categories: [MoneyCategory] = []) {
        self.accounts = accounts
        categoryList = categories
    }

    /// The accounts a line can go to: not archived.
    var openAccounts: [MoneyAccount] { accounts.filter { !$0.archived } }

    /// The open categories of a kind (expense or income).
    func categories(of kind: String) -> [MoneyCategory] {
        categoryList.filter { $0.kind == kind && !$0.archived }
    }

    func reload() async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let today = Day.string(), yesterday = Day.string(-1)
        let first = String(today.prefix(8)) + "01"
        // Yesterday may be last month's: the rows reach back to it.
        let from = min(first, yesterday)

        async let report: MoneyReport? = fetch("money/reports/period",
                                               ["kind": "month", "date": today, "tz": Day.zone])
        // Archived ones too: rows of the month still name them; the pickers
        // leave them out (openAccounts, the budget and transfer sheets).
        async let categories: [MoneyCategory]? = fetch("money/categories", ["archived": "true"])
        async let accounts: [MoneyAccount]? = fetch("money/accounts", ["archived": "true"])
        async let balances: [MoneyBalances]? = fetch("money/reports/balances")
        async let rows: [MoneyTransaction]? = fetch("money/transactions",
                                                    ["from": from, "to": today, "limit": "200"])
        async let currencies: [MoneyCurrencyInfo]? = fetch("money/currencies")
        let (r, c, a, b, t, cur) = await (report, categories, accounts, balances, rows, currencies)
        let rates = await self.rates(for: Set((b ?? []).map(\.currency)))
        guard ticket == self.ticket else { return }

        let nothing = r == nil && c == nil && a == nil && b == nil && t == nil
        if nothing && phase == .loading && link.offline { return }

        // A source that failed keeps what it showed this month: a failed
        // report must not read as "no spending yet".
        let cats = c ?? self.categoryList, accs = a ?? self.accounts
        if let t { transactions = Dictionary(t.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        let name = Words.monthName(.now)
        var s = month.monthName == name ? month : Snapshot()
        s.monthName = name
        if let r {
            s.totals = Self.totals(r, cats)
            s.categories = Self.categories(r, cats)
            s.budgets = Self.budgets(r, cats)
        }
        if let txs = t {
            s.todayLine = Self.todayLine(txs, today: today, yesterday: yesterday)
            func row(_ tx: MoneyTransaction) -> Tx {
                Self.row(tx, cats: cats, accounts: accs, today: today, yesterday: yesterday)
            }
            s.recent = txs.filter { $0.type == "expense" }.prefix(5).map(row)
            s.incomes = txs.filter { $0.type == "income" && $0.date >= first }.map(row)
        }
        if let b {
            var decimals: [String: Int] = [:]
            for x in cur ?? [] { decimals[x.code] = x.decimals }
            s.balances = Self.balances(b, decimals: decimals, perUsd: rates)
        }

        month = s
        if a != nil { self.accounts = accs }
        if c != nil { categoryList = cats }
        phase = .shown
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:]) async -> T? {
        try? await link.get(path, q)
    }

    // MARK: Building the month

    /// One total per currency, the biggest spending first. A currency's
    /// budget is the sum of `budget_max` of the expense categories whose
    /// budget is in it; with none, no budget.
    nonisolated static func totals(_ r: MoneyReport, _ cats: [MoneyCategory]) -> [Total] {
        r.blocks.map { b in
            let budgets = cats.filter { $0.kind == "expense" && $0.budgetCurrency == b.currency }
                .compactMap(\.budgetMax)
            return Total(currency: b.currency, expense: b.expense, income: b.income,
                         budget: budgets.isEmpty ? nil : budgets.reduce(0, +))
        }
        .sorted { $0.expense > $1.expense }
    }

    /// The categories with spending, each currency's biggest first. The
    /// currencies follow `totals` and are never compared with each other.
    nonisolated static func categories(_ r: MoneyReport, _ cats: [MoneyCategory]) -> [Category] {
        lines(r, cats).filter { $0.spent > 0 }
    }

    /// The categories with a budget in the currency of their line.
    nonisolated static func budgets(_ r: MoneyReport, _ cats: [MoneyCategory]) -> [Category] {
        lines(r, cats).filter { $0.budget != nil }
    }

    nonisolated private static func lines(_ r: MoneyReport, _ cats: [MoneyCategory]) -> [Category] {
        let names = Dictionary(cats.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return r.blocks.sorted { $0.expense > $1.expense }.flatMap { b in
            b.categories.sorted { $0.spent > $1.spent }.map { l in
                Category(id: b.currency + "/" + l.categoryId, title: names[l.categoryId] ?? "Без категории",
                         currency: b.currency, spent: l.spent, budget: l.budget)
            }
        }
    }

    /// "Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $": the posted expenses of
    /// the two days, each currency on its own; nil when both are quiet. A
    /// pending row (a bank's hold, not confirmed yet) is left out.
    nonisolated static func todayLine(_ txs: [MoneyTransaction], today: String, yesterday: String) -> String? {
        let spent = txs.filter { $0.type == "expense" && $0.status == "posted" }
        // The currency used most often comes first.
        let uses = Dictionary(grouping: spent, by: \.currency).mapValues(\.count)
        func day(_ date: String) -> String? {
            var sums: [String: Double] = [:]
            for tx in spent where tx.date == date { sums[tx.currency, default: 0] += tx.amount }
            let order = sums.keys.sorted { (uses[$0] ?? 0, $1) > (uses[$1] ?? 0, $0) }
            let parts = order.map { money(sums[$0]!, $0) }
            return parts.isEmpty ? nil : parts.joined(separator: " и ")
        }
        let t = day(today), y = day(yesterday)
        if t == nil && y == nil { return nil }
        let head = "Сегодня " + (t ?? "трат нет")
        return y.map { head + " · вчера " + $0 } ?? head
    }

    /// A row in words: when, category and account, the merchant (with
    /// "ждет" for a pending row), the amount.
    nonisolated static func row(_ tx: MoneyTransaction, cats: [MoneyCategory], accounts: [MoneyAccount],
                                today: String, yesterday: String) -> Tx {
        let leading: String
        if tx.date == today { leading = tx.time.map(Day.clock) ?? "сегодня" }
        else if tx.date == yesterday { leading = "вчера" }
        else { leading = Words.dayLabel(tx.date) }
        let category = tx.categoryId.flatMap { id in cats.first { $0.id == id }?.name } ?? "Без категории"
        let title = accounts.first { $0.id == tx.accountId }.map { category + " · " + $0.name } ?? category
        let income = tx.type == "income"
        let who = tx.merchant.isEmpty ? tx.name : tx.merchant
        return Tx(id: tx.id, leading: leading, title: title,
                  subtitle: tx.status == "pending" ? (who.isEmpty ? "ждет" : who + " · ждет") : who,
                  value: (income ? "+" : "") + money(tx.amount, tx.currency), income: income)
    }

    /// Units of each currency per US dollar today, for ordering only; a
    /// currency without a rate is left out.
    private func rates(for codes: Set<String>) async -> [String: Double] {
        var out: [String: Double] = ["USD": 1]
        for code in codes where code != "USD" {
            let r: MoneyRate? = await fetch("money/rates", ["quote": code, "tz": Day.zone])
            if let r, r.perUsd > 0 { out[code] = r.perUsd }
        }
        return out
    }

    /// The groups with archived accounts left out, each amount to the
    /// smallest unit of its currency, biggest in dollars first: the groups by
    /// their total, the accounts in a group by their balance. The dollars
    /// only order; a currency without a rate goes after those with one.
    nonisolated static func balances(_ groups: [MoneyBalances], decimals: [String: Int] = [:],
                                     perUsd: [String: Double] = [:]) -> [Balance] {
        func usd(_ amount: Double, _ currency: String) -> Double? { perUsd[currency].map { amount / $0 } }
        func before(_ a: Double?, _ b: Double?) -> Bool {
            switch (a, b) {
            case let (x?, y?): x > y
            case (_?, nil): true
            default: false
            }
        }
        return groups.map { g in
            let d = decimals[g.currency] ?? defaultDecimals(g.currency)
            let open: [MoneyAccount] = g.accounts.filter { !$0.archived }
            let made: [Acc] = open.map { (x: MoneyAccount) -> Acc in
                Acc(id: x.id, title: x.name, bank: x.bank, balance: money(x.balance, x.currency, decimals: d),
                    amount: x.balance, usd: usd(x.balance, x.currency))
            }
            let accs: [Acc] = made.sorted { (a: Acc, b: Acc) -> Bool in
                if before(a.usd, b.usd) { return true }
                return a.usd == nil && b.usd == nil && a.amount > b.amount
            }
            let shown = d > 2 ? Num.amount(g.total, decimals: d) : Num.int(Int(g.total.rounded()))
            return Balance(currency: g.currency, total: g.total, accounts: accs, shown: shown,
                           usd: usd(g.total, g.currency))
        }
        .sorted { before($0.usd, $1.usd) }
    }

    /// Every account of every currency in one list, biggest in dollars first;
    /// those without a rate after, by their group's order.
    nonisolated static func ordered(_ groups: [Balance]) -> [Acc] {
        let all = groups.flatMap(\.accounts)
        let known = all.filter { $0.usd != nil }.sorted { $0.usd! > $1.usd! }
        return known + all.filter { $0.usd == nil }
    }

    /// Without the currency list: 8 for bitcoin, 2 for the rest.
    nonisolated static func defaultDecimals(_ code: String) -> Int {
        ["BTC", "ETH"].contains(code) ? 8 : 2
    }

    /// "2 400 ₸", "3,99 $": an amount and its currency's sign, with plain
    /// spaces as the design's rows have them.
    nonisolated static func money(_ amount: Double, _ currency: String, decimals: Int? = nil) -> String {
        let n = Num.amount(amount, decimals: decimals ?? defaultDecimals(currency))
        return n.replacingOccurrences(of: "\u{202F}", with: " ") + " " + Words.currency(currency)
    }
}

extension MoneyModel {
    /// The design's accounts and categories (-demo 1).
    static let demoAccounts: [MoneyAccount] = [
        .init(id: "kaspi", name: "Kaspi", bank: "Kaspi", kind: "card", currency: "KZT", balance: 412_300, archived: false),
        .init(id: "cash", name: "Наличные", bank: "", kind: "cash", currency: "KZT", balance: 28_000, archived: false),
        .init(id: "freedom", name: "Freedom USD", bank: "Freedom", kind: "card", currency: "USD", balance: 1840,
              archived: false),
    ]

    static let demoCategories: [MoneyCategory] = [
        ("food", "Еда"), ("cafe", "Кафе"), ("transport", "Транспорт"), ("home", "Жилье"), ("health", "Здоровье"),
        ("subs", "Подписки"),
    ].map { MoneyCategory(id: $0.0, name: $0.1, kind: "expense", budgetMax: nil, budgetCurrency: nil, archived: false) }
}

extension MoneyModel.Snapshot {
    /// The month the design was drawn on: November 2026, in Almaty.
    /// Shown with the -demo launch argument (tools/shots.sh).
    static let demo: Self = {
        typealias C = MoneyModel.Category
        let categories: [C] = [
            .init(id: "food", title: "Еда", currency: "KZT", spent: 61_200, budget: 90_000),
            .init(id: "cafe", title: "Кафе", currency: "KZT", spent: 23_800, budget: 20_000),
            .init(id: "transport", title: "Транспорт", currency: "KZT", spent: 9_600, budget: 15_000),
            .init(id: "home", title: "Жилье", currency: "KZT", spent: 80_000, budget: 80_000),
            .init(id: "health", title: "Здоровье", currency: "KZT", spent: 11_800, budget: nil),
            .init(id: "subs", title: "Подписки", currency: "USD", spent: 24, budget: 40),
        ]
        return Self(
            monthName: "ноябрь",
            totals: [.init(currency: "KZT", expense: 186_400, income: 984_120, budget: 300_000),
                     .init(currency: "USD", expense: 240, income: 1200, budget: 600)],
            todayLine: "Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $",
            categories: categories,
            recent: [
                .init(id: "r1", leading: "13:20", title: "Кафе · Kaspi", subtitle: "Капучино, сырник",
                      value: "2 400 ₸", income: false),
                .init(id: "r2", leading: "09:05", title: "Транспорт · Kaspi", subtitle: "Яндекс Go",
                      value: "1 600 ₸", income: false),
                .init(id: "r3", leading: "вчера", title: "Подписки · Freedom", subtitle: "iCloud+",
                      value: "3 $", income: false),
            ],
            incomes: [
                .init(id: "i1", leading: "5 нояб.", title: "Зарплата", subtitle: "", value: "+980 000 ₸", income: true),
                .init(id: "i2", leading: "3 нояб.", title: "Upwork, клиент A", subtitle: "", value: "+1 200 $",
                      income: true),
                .init(id: "i3", leading: "1 нояб.", title: "Кэшбэк Kaspi", subtitle: "", value: "+4 120 ₸", income: true),
            ],
            balances: MoneyModel.balances([
                .init(currency: "KZT", total: 440_300, accounts: [
                    .init(id: "kaspi", name: "Kaspi Gold", bank: "Kaspi", kind: "card", currency: "KZT",
                          balance: 412_300, archived: false),
                    .init(id: "cash", name: "Наличные", bank: "", kind: "cash", currency: "KZT",
                          balance: 28_000, archived: false),
                    .init(id: "halyk", name: "Halyk депозит", bank: "Halyk", kind: "deposit", currency: "KZT",
                          balance: 0, archived: false),
                ]),
                .init(currency: "USD", total: 1840, accounts: [
                    .init(id: "freedom", name: "Freedom USD", bank: "Freedom", kind: "card", currency: "USD",
                          balance: 1840, archived: false),
                ]),
                .init(currency: "EUR", total: 620, accounts: [
                    .init(id: "wise", name: "Wise EUR", bank: "Wise", kind: "card", currency: "EUR",
                          balance: 620, archived: false),
                    .init(id: "forte", name: "Forte EUR", bank: "ForteBank", kind: "card", currency: "EUR",
                          balance: 0, archived: false),
                ]),
                .init(currency: "BTC", total: 0.0057635, accounts: [
                    .init(id: "btc", name: "BTC Wallet", bank: "", kind: "other", currency: "BTC",
                          balance: 0.0057635, archived: false),
                ]),
            // Rates made up for the example day, to order it as the app does.
            ], perUsd: ["KZT": 505, "USD": 1, "EUR": 0.86, "BTC": 0.0000098]),
            budgets: categories.filter { $0.budget != nil })
    }()
}

extension MoneyModel {
    /// The raw rows behind the demo's latest (the editing sheet reads them).
    static let demoTransactions: [String: MoneyTransaction] = Dictionary(uniqueKeysWithValues: [
        MoneyTransaction(id: "r1", type: "expense", date: "2026-11-09", time: "13:20", accountId: "kaspi",
                         currency: "KZT", amount: 2400, categoryId: "cafe", merchant: "Капучино, сырник",
                         name: "Кафе", status: "posted"),
        MoneyTransaction(id: "r2", type: "expense", date: "2026-11-09", time: "09:05", accountId: "kaspi",
                         currency: "KZT", amount: 1600, categoryId: "transport", merchant: "Яндекс Go",
                         name: "Такси", status: "posted"),
        MoneyTransaction(id: "r3", type: "expense", date: "2026-11-08", time: nil, accountId: "freedom",
                         currency: "USD", amount: 3, categoryId: "subs", merchant: "iCloud+", name: "Подписка",
                         status: "posted"),
    ].map { ($0.id, $0) })
}
