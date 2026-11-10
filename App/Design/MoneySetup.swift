import Observation
import SwiftUI

// MARK: Model

/// Money's setup: a new account, a transfer between accounts (an exchange
/// when the currencies differ, cash drawn when it goes to a cash account),
/// a category's monthly budget.
///
/// Online at once (life-os-cpp src/api/MoneyController.cpp): POST
/// money/accounts {name, bank, kind, currency, opening_balance}, POST
/// money/transfers {date, from_account_id, to_account_id, amount_sent,
/// amount_received only between currencies, fee}, PATCH
/// money/categories/{id} {budget_max, budget_currency} (both or neither).
/// Money reloads past its cache after.
@MainActor
@Observable
final class MoneySetup {
    private(set) var busy = false
    private(set) var problem: String?
    private let demo: Bool

    init(demo: Bool) { self.demo = demo }

    func post(_ method: String, _ path: String, _ json: [String: Any]) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            _ = try await LifeOS.shared.call(method, path, body: try JSONSerialization.data(withJSONObject: json))
            Link.shared.touched("money")
            return true
        } catch {
            problem = Self.say(error)
            return false
        }
    }

    /// Any write online at once (DELETE without a body); the section's
    /// answers go old.
    func send(_ method: String, _ path: String, _ json: [String: Any]? = nil) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
            _ = try await LifeOS.shared.call(method, path, body: body)
            Link.shared.touched("money")
            return true
        } catch {
            problem = Self.say(error)
            return false
        }
    }

    nonisolated static func say(_ error: Error) -> String {
        if case let LifeOS.Failure.api(_, _, message) = error {
            if message.contains("same currency") { return "Валюта одна: сумму получения не указывают." }
            if message.contains("different currencies") { return "Валюты разные: нужна сумма, которая пришла." }
            if message.contains("two different accounts") { return "Нужны два разных счета." }
        }
        return SettingsModel.say(error)
    }

    nonisolated static let kinds = ["card", "cash", "deposit", "other"]

    nonisolated static func kindTitle(_ k: String) -> String {
        switch k {
        case "card": "Карта"
        case "cash": "Наличные"
        case "deposit": "Вклад"
        default: "Другое"
        }
    }

    /// An amount typed by hand, cut to its currency's decimals; nil when
    /// empty or not above zero.
    nonisolated static func amount(_ s: String, _ currency: String) -> Double? {
        FreelanceModel.parse(s, currency: currency)
    }
}

/// What the money sheets make.
enum MoneySheet: Identifiable {
    case account
    /// A transfer; `exchange` asks for another currency, `cash` for a cash account.
    case transfer(exchange: Bool, cash: Bool)
    case budget(MoneyCategory)

    var id: String {
        switch self {
        case .account: "account"
        case let .transfer(e, c): "transfer-\(e)-\(c)"
        case let .budget(c): "budget-" + c.id
        }
    }
}

struct MoneySheetView: View {
    let sheet: MoneySheet

    var body: some View {
        switch sheet {
        case .account: NewAccountSheet()
        case let .transfer(e, c): TransferSheet(exchange: e, cash: c)
        case let .budget(c): BudgetSheet(category: c)
        }
    }
}

// MARK: Account

struct NewAccountSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var bank = ""
    @State private var kind = 0
    @State private var currency = 0
    @State private var other = ""
    @State private var opening = ""

    private var setup: MoneySetup { shell.moneySetup }
    private var currencies: [String] {
        var seen = Set<String>()
        return (shell.money.accounts.map(\.currency) + ["KZT", "USD", "EUR"]).filter { seen.insert($0).inserted } + ["Другая"]
    }
    private var code: String {
        let c = currencies[min(currency, currencies.count - 1)]
        return c == "Другая" ? other.trimmingCharacters(in: .whitespaces).uppercased() : c
    }
    private var ready: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && code.count >= 3
            && (opening.isEmpty || FoodSetup.number(opening) != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Новый счет") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormField(prompt: "Название, например Kaspi Gold", text: $name)
                    FormField(prompt: "Банк, если есть", text: $bank)
                    Pills(items: MoneySetup.kinds.map(MoneySetup.kindTitle), selected: $kind)
                    Text("Валюта счета потом не меняется.").font(Typo.meta).foregroundStyle(Palette.ink2)
                    Pills(items: currencies.map { $0 == "Другая" ? $0 : "\(Words.currency($0)) \($0)" }, selected: $currency)
                    if currencies[min(currency, currencies.count - 1)] == "Другая" {
                        FormField(prompt: "Код валюты, например BTC", text: $other)
                            .textInputAutocapitalization(.characters)
                    }
                    FormNumber(title: "Остаток сейчас", unit: code, text: $opening)
                    FormSave(title: "Завести счет", ready: ready, busy: setup.busy, problem: setup.problem) {
                        var json: [String: Any] = [
                            "name": name.trimmingCharacters(in: .whitespaces),
                            "bank": bank.trimmingCharacters(in: .whitespaces),
                            "kind": MoneySetup.kinds[kind], "currency": code,
                        ]
                        if let v = FoodSetup.number(opening) {
                            json["opening_balance"] = v
                            json["opening_date"] = Day.string()
                        }
                        Task {
                            if await setup.post("POST", "money/accounts", json) {
                                await shell.money.reload()
                                dismiss()
                            }
                        }
                    }
                }
                .padding(Space.edge)
            }
        }
    }
}

// MARK: Transfer

/// Money moved between two accounts: in one currency only what was sent;
/// between currencies also what came, so the rate is the bank's own.
struct TransferSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let exchange: Bool
    let cash: Bool

    @State private var from: String?
    @State private var to: String?
    @State private var sent = ""
    @State private var received = ""
    @State private var fee = ""
    @State private var date = Date.now
    @State private var note = ""

    private var setup: MoneySetup { shell.moneySetup }
    private var open: [MoneyAccount] { shell.money.accounts.filter { !$0.archived } }
    private var source: MoneyAccount? { open.first { $0.id == from } }
    private var target: MoneyAccount? { open.first { $0.id == to } }
    private var targets: [MoneyAccount] {
        open.filter { a in
            a.id != from && (!cash || a.kind == "cash")
                && (!exchange || source.map { a.currency != $0.currency } ?? true)
        }
    }
    private var differ: Bool { source != nil && target != nil && source?.currency != target?.currency }
    private var sentValue: Double? { source.flatMap { MoneySetup.amount(sent, $0.currency) } }
    private var receivedValue: Double? { target.flatMap { MoneySetup.amount(received, $0.currency) } }
    private var ready: Bool {
        source != nil && target != nil && sentValue != nil && (!differ || receivedValue != nil)
            && (fee.isEmpty || FoodSetup.number(fee) != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: exchange ? "Обмен" : cash ? "Снять наличные" : "Перевод") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    VStack(spacing: 0) {
                        accountMenu("Откуда", open.filter { !cash || $0.kind != "cash" }, $from)
                        accountMenu("Куда", targets, $to)
                            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                    }
                    .padding(.horizontal, Space.l)
                    .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    if cash && targets.isEmpty && from != nil {
                        Text("Счета наличных пока нет: заведи его кнопкой «Новый счет».").font(Typo.meta)
                            .foregroundStyle(Palette.ink2)
                    }

                    FormNumber(title: "Ушло", unit: source?.currency ?? "", text: $sent)
                    if differ {
                        FormNumber(title: "Пришло", unit: target?.currency ?? "", text: $received)
                        if let s = sentValue, let r = receivedValue, let a = source, let b = target {
                            Text(TransferSheet.rate(s, a.currency, r, b.currency)).font(Typo.meta)
                                .foregroundStyle(Palette.ink2)
                        }
                    }
                    FormNumber(title: "Комиссия", unit: source?.currency ?? "", text: $fee)
                    FormDate(title: "День", date: $date)
                    FormField(prompt: "Заметка", text: $note)

                    FormSave(title: "Записать", ready: ready, busy: setup.busy, problem: setup.problem) {
                        guard let from, let to, let s = sentValue else { return }
                        var json: [String: Any] = ["date": Day.string(from: date), "from_account_id": from,
                                                   "to_account_id": to, "amount_sent": s,
                                                   "note": note.trimmingCharacters(in: .whitespaces)]
                        if differ, let r = receivedValue { json["amount_received"] = r }
                        if let f = FoodSetup.number(fee), f > 0 { json["fee"] = f }
                        Task {
                            if await setup.post("POST", "money/transfers", json) {
                                await shell.money.reload()
                                dismiss()
                            }
                        }
                    }
                }
                .padding(Space.edge)
            }
        }
        .onAppear { from = open.first { !cash || $0.kind != "cash" }?.id }
        .onChange(of: from) { _, _ in if let to, !targets.contains(where: { $0.id == to }) { self.to = nil } }
    }

    private func accountMenu(_ title: String, _ list: [MoneyAccount], _ pick: Binding<String?>) -> some View {
        Menu {
            ForEach(list) { a in
                Button("\(a.name) · \(MoneyModel.money(a.balance, a.currency))") { pick.wrappedValue = a.id }
            }
        } label: {
            HStack {
                Text(title).font(Typo.body).foregroundStyle(Palette.ink)
                Spacer()
                Text(list.first { $0.id == pick.wrappedValue }.map { "\($0.name) · \($0.currency)" } ?? "выбрать")
                    .font(Typo.body).foregroundStyle(Palette.ink2).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink3)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
    }

    /// "1 $ = 512,4 ₸": the rate the two amounts make, the bigger side up.
    nonisolated static func rate(_ sent: Double, _ a: String, _ received: Double, _ b: String) -> String {
        guard sent > 0, received > 0 else { return "" }
        let (one, other, per) = received >= sent ? (a, b, received / sent) : (b, a, sent / received)
        return "1 \(Words.currency(one)) = \(Num.dec(per, per >= 100 ? 1 : 4)) \(Words.currency(other))"
    }
}

// MARK: Budget

/// A category's monthly limit in one currency, or none.
struct BudgetSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let category: MoneyCategory

    @State private var amount = ""
    @State private var currency = 0

    private var setup: MoneySetup { shell.moneySetup }
    private var currencies: [String] {
        var seen = Set<String>()
        return ([category.budgetCurrency].compactMap { $0 } + shell.money.accounts.map(\.currency) + ["KZT", "USD"])
            .filter { seen.insert($0).inserted }
    }
    private var code: String { currencies[min(currency, currencies.count - 1)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Бюджет: " + category.name) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text("Сколько можно потратить в этой категории за месяц.").font(Typo.meta)
                        .foregroundStyle(Palette.ink2)
                    Pills(items: currencies.map { "\(Words.currency($0)) \($0)" }, selected: $currency)
                    FormNumber(title: "В месяц", unit: code, text: $amount)
                    FormSave(title: "Сохранить", ready: MoneySetup.amount(amount, code) != nil, busy: setup.busy,
                             problem: setup.problem) {
                        guard let v = MoneySetup.amount(amount, code) else { return }
                        save(["budget_max": v, "budget_currency": code])
                    }
                    if category.budgetMax != nil {
                        Button("Убрать бюджет", role: .destructive) {
                            save(["budget_max": NSNull(), "budget_currency": NSNull()])
                        }
                        .font(Typo.callout).foregroundStyle(Palette.alert).frame(minHeight: 44)
                    }
                }
                .padding(Space.edge)
            }
        }
        .onAppear { if let b = category.budgetMax { amount = Num.trim(b) } }
    }

    private func save(_ json: [String: Any]) {
        Task {
            if await setup.post("PATCH", "money/categories/\(category.id)", json) {
                await shell.money.reload()
                dismiss()
            }
        }
    }
}
