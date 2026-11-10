import Foundation
import Observation

// MARK: Wire (life-os-cpp src/api/PracticeController.cpp, repositories/practice)

/// An amount in one currency: what a client paid, what a deal brought.
struct CurrencyAmount: Decodable, Sendable, Equatable {
    let currency: String
    var amount: Double
}

/// A client of the practice with its open deals and income per currency.
struct FreelanceClient: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let contact: String
    let note: String
    let openDeals: Int
    var income: [CurrencyAmount]
}

/// A deal: its stage, its value (an amount and a currency, or neither), the
/// income it brought per currency and its open next steps (tasks with its
/// deal_id).
struct FreelanceDeal: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let clientId: String
    let clientName: String?
    let title: String
    /// lead, negotiation, active, done or lost.
    var stage: String
    let value: Double?
    let currency: String?
    let startDate: String?
    let endDate: String?
    let note: String
    let openTasks: Int
    var received: [CurrencyAmount]

    var open: Bool { FreelanceModel.openStages.contains(stage) }
}

/// An income or an expense of the practice, positive, in its own currency.
struct FreelanceEntry: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    /// income or expense.
    let kind: String
    let date: String
    let amount: Double
    let currency: String
    let clientId: String?
    let clientName: String?
    let dealId: String?
    let dealTitle: String?
    let note: String
    /// Written here and not yet taken by the server.
    var waiting = false

    enum CodingKeys: String, CodingKey {
        case id, kind, date, amount, currency, clientId, clientName, dealId, dealTitle, note
    }
}

/// A month's totals in one currency; two currencies are never added.
struct FreelanceTotal: Decodable, Sendable, Equatable {
    let currency: String
    var income: Double
    var expense: Double
    var net: Double
    var entries: Int
}

/// GET practice/months: one month of the year with its totals per currency.
struct FreelanceMonth: Decodable, Sendable, Equatable {
    /// YYYY-MM.
    let month: String
    var entries: Int
    var totals: [FreelanceTotal]
}

// MARK: Model

/// The practice section: the month's income per currency, the open deals by
/// stage, the clients, the latest entries and the year by month; a deal
/// opened with its next steps.
///
/// Sources (life-os-cpp src/api/PracticeController.hpp): GET
/// practice/clients, practice/deals (open stages first), practice/entries
/// {limit}, practice/months {year}; GET tasks/items {deal} for a deal's
/// steps. Writes through the outbox: POST practice/entries, PATCH
/// practice/deals/{id} {stage}, POST tasks/items {title, area, deal_id},
/// PATCH tasks/items/{id} {status}. A new deal (and a new client for it) is
/// made online at once: the entries that follow need its id.
@MainActor
@Observable
final class FreelanceModel {
    struct Snapshot: Equatable {
        var clients: [FreelanceClient] = []
        var deals: [FreelanceDeal] = []
        var entries: [FreelanceEntry] = []
        var months: [FreelanceMonth] = []

        var empty: Bool { clients.isEmpty && deals.isEmpty && entries.isEmpty }
        var openDeals: [FreelanceDeal] { deals.filter(\.open) }
        var closedDeals: [FreelanceDeal] { deals.filter { !$0.open } }

        /// The totals of one month (YYYY-MM), per currency.
        func totals(_ month: String) -> [FreelanceTotal] {
            months.first { $0.month == month }?.totals ?? []
        }
    }

    nonisolated static let stages = ["lead", "negotiation", "active", "done", "lost"]
    nonisolated static let openStages = ["lead", "negotiation", "active"]

    private(set) var phase: Phase = .loading
    private(set) var day = Snapshot()
    /// A deal's steps, by deal id, once opened.
    private(set) var steps: [String: [TaskItem]] = [:]
    /// A new deal on its way to the server.
    private(set) var busy = false
    private(set) var problem: String?

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            day = Self.demoSnapshot
            steps = Self.demoSteps
            phase = .shown
        }
    }

    /// Today, the clock's or the demo's.
    var date: String { demo ? FoodModel.Snapshot.demoDate : Day.string() }
    var month: String { String(date.prefix(7)) }

    /// The menu's line: the open deals, "2 сделки в работе", else nothing.
    var menuNote: String {
        let open = day.openDeals
        guard !open.isEmpty else { return "" }
        let active = open.filter { $0.stage == "active" }.count
        var parts = [Words.plural(open.count, "открытая сделка", "открытые сделки", "открытых сделок")]
        if active > 0 && active < open.count { parts.append("в работе \(active)") }
        return parts.joined(separator: ", ")
    }

    func reload(fresh: Bool = false) async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        async let c: [FreelanceClient]? = fetch("practice/clients", fresh: fresh)
        async let d: [FreelanceDeal]? = fetch("practice/deals", fresh: fresh)
        async let e: [FreelanceEntry]? = fetch("practice/entries", ["limit": "30"], fresh: fresh)
        async let m: [FreelanceMonth]? = fetch("practice/months", ["year": String(date.prefix(4))], fresh: fresh)
        let (clients, deals, entries, months) = await (c, d, e, m)
        guard ticket == self.ticket else { return }
        if clients == nil && deals == nil && entries == nil && phase == .loading && link.offline { return }
        var s = Snapshot(clients: clients ?? day.clients, deals: deals ?? day.deals,
                         entries: entries ?? day.entries, months: months ?? day.months)
        Self.apply(link.outbox.effects, to: &s)
        day = s
        phase = .shown
    }

    /// A deal's steps: its tasks, open first.
    func open(_ deal: FreelanceDeal) async {
        guard !demo else { return }
        guard var list: [TaskItem] = await fetch("tasks/items", ["deal": deal.id, "limit": "200"]) else { return }
        Self.apply(link.outbox.effects, deal: deal.id, to: &list)
        steps[deal.id] = list
    }

    /// An income or an expense, shown at once in the entries and the month.
    func record(kind: String, amount: Double, currency: String, date: String, client: String?, deal: String?,
                note: String) {
        var json: [String: Any] = ["kind": kind, "date": date, "amount": amount, "currency": currency,
                                   "note": note.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let client { json["client_id"] = client }
        if let deal { json["deal_id"] = deal }
        var w = Write("POST", "practice/entries", json: json)
        let effect = Effect.freelanceEntry(tempId: w.id.uuidString.lowercased(), kind: kind, date: date,
                                          amount: amount, currency: currency, client: client, deal: deal,
                                          note: json["note"] as? String ?? "")
        w.effect = effect
        Self.apply([effect], to: &day)
        guard !demo else { return }
        link.outbox.send(w)
    }

    /// A deal moved to another stage.
    func setStage(_ deal: FreelanceDeal, _ stage: String) {
        guard stage != deal.stage else { return }
        let effect = Effect.dealStage(id: deal.id, stage: stage)
        Self.apply([effect], to: &day)
        guard !demo else { return }
        link.outbox.send(Write("PATCH", "practice/deals/\(deal.id)", json: ["stage": stage], effect: effect))
    }

    /// A step of a deal closed or opened again.
    func toggle(_ t: TaskItem, of deal: String) {
        let effect = Effect.taskStatus(id: t.id, done: !t.done)
        if var list = steps[deal] { Self.apply([effect], deal: deal, to: &list); steps[deal] = list }
        guard !demo else { return }
        link.outbox.send(Write("PATCH", "tasks/items/\(t.id)", query: ["tz": Day.zone],
                               json: ["status": t.done ? "open" : "done"], effect: effect))
    }

    /// The next step of a deal: a task with its deal_id.
    func addStep(_ title: String, to deal: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var w = Write("POST", "tasks/items", query: ["tz": Day.zone],
                      json: ["title": title, "area": "projects", "deal_id": deal])
        let effect = Effect.dealStep(deal: deal, tempId: w.id.uuidString.lowercased(), title: title)
        w.effect = effect
        var list = steps[deal] ?? []
        Self.apply([effect], deal: deal, to: &list)
        steps[deal] = list
        guard !demo else { return }
        link.outbox.send(w)
    }

    /// A new deal, for a client of the list (`client`) or a new one by its
    /// name. Online at once; true when the server took it.
    func createDeal(title: String, client: String?, newClient: String, stage: String, value: Double?,
                    currency: String?) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            var clientId = client
            if clientId == nil {
                let made: FreelanceClient = try await ask("POST", "practice/clients",
                                                         ["name": newClient.trimmingCharacters(in: .whitespaces)])
                clientId = made.id
            }
            var json: [String: Any] = ["client_id": clientId!, "title": title.trimmingCharacters(in: .whitespaces),
                                       "stage": stage]
            if let value, let currency { json["value"] = value; json["currency"] = currency }
            let _: FreelanceDeal = try await ask("POST", "practice/deals", json)
            await reload(fresh: true)
            return true
        } catch {
            problem = SettingsModel.say(error)
            return false
        }
    }

    /// An entry taken out, online at once; the lists are read again.
    func delete(entry e: FreelanceEntry) async {
        guard !demo else { day.entries.removeAll { $0.id == e.id }; return }
        do {
            _ = try await LifeOS.shared.call("DELETE", "practice/entries/\(e.id)")
            Link.shared.touched("practice")
            await reload(fresh: true)
        } catch {
            problem = SettingsModel.say(error)
        }
    }

    private func ask<T: Decodable>(_ method: String, _ path: String, _ json: [String: Any]) async throws -> T {
        let body = try JSONSerialization.data(withJSONObject: json)
        return try Wire.decode(T.self, from: try await LifeOS.shared.call(method, path, body: body))
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:],
                                                fresh: Bool = false) async -> T? {
        try? await link.get(path, q, fresh: fresh)
    }

    // MARK: Overlay

    /// The waiting entries and stage moves laid over the lists.
    nonisolated static func apply(_ effects: [Effect], to s: inout Snapshot) {
        for e in effects {
            switch e {
            case let .freelanceEntry(tempId, kind, date, amount, currency, client, deal, note):
                guard !s.entries.contains(where: { $0.id == tempId }) else { continue }
                let entry = FreelanceEntry(id: tempId, kind: kind, date: date, amount: amount, currency: currency,
                                          clientId: client,
                                          clientName: s.clients.first { $0.id == client }?.name,
                                          dealId: deal, dealTitle: s.deals.first { $0.id == deal }?.title,
                                          note: note, waiting: true)
                s.entries.insert(entry, at: 0)
                s.entries.sort { $0.date > $1.date }
                add(entry, to: &s.months)
                if kind == "income" {
                    if let i = s.deals.firstIndex(where: { $0.id == deal }) {
                        s.deals[i].received = adding(amount, currency, to: s.deals[i].received)
                    }
                    if let i = s.clients.firstIndex(where: { $0.id == client }) {
                        s.clients[i].income = adding(amount, currency, to: s.clients[i].income)
                    }
                }
            case let .dealStage(id, stage):
                guard let i = s.deals.firstIndex(where: { $0.id == id }) else { continue }
                s.deals[i].stage = stage
                // The list's order: by stage, as the server sorts it.
                let order = stages
                s.deals = s.deals.enumerated().sorted {
                    let a = order.firstIndex(of: $0.element.stage) ?? 9, b = order.firstIndex(of: $1.element.stage) ?? 9
                    return a == b ? $0.offset < $1.offset : a < b
                }.map(\.element)
            default:
                continue
            }
        }
    }

    /// The waiting ticks and new steps laid over a deal's steps.
    nonisolated static func apply(_ effects: [Effect], deal: String, to list: inout [TaskItem]) {
        for e in effects {
            switch e {
            case let .taskStatus(id, done):
                for i in list.indices where list[i].id == id { list[i].status = done ? "done" : "open" }
            case let .dealStep(d, tempId, title) where d == deal:
                guard !list.contains(where: { $0.id == tempId }) else { continue }
                list.append(TaskItem(id: tempId, title: title, area: "projects", due: nil, nextStep: "", note: "",
                                     status: "open", projectTitle: nil, goalTitle: nil))
            default:
                continue
            }
        }
    }

    nonisolated private static func add(_ e: FreelanceEntry, to months: inout [FreelanceMonth]) {
        let key = String(e.date.prefix(7))
        let income = e.kind == "income" ? e.amount : 0, expense = e.kind == "expense" ? e.amount : 0
        if !months.contains(where: { $0.month == key }) {
            months.append(FreelanceMonth(month: key, entries: 0, totals: []))
            months.sort { $0.month > $1.month }
        }
        let m = months.firstIndex { $0.month == key }!
        months[m].entries += 1
        if let t = months[m].totals.firstIndex(where: { $0.currency == e.currency }) {
            months[m].totals[t].income += income
            months[m].totals[t].expense += expense
            months[m].totals[t].net += income - expense
            months[m].totals[t].entries += 1
        } else {
            months[m].totals.append(FreelanceTotal(currency: e.currency, income: income, expense: expense,
                                                  net: income - expense, entries: 1))
            months[m].totals.sort { $0.currency < $1.currency }
        }
    }

    nonisolated private static func adding(_ amount: Double, _ currency: String,
                                           to list: [CurrencyAmount]) -> [CurrencyAmount] {
        var list = list
        if let i = list.firstIndex(where: { $0.currency == currency }) {
            list[i].amount += amount
        } else {
            list.append(CurrencyAmount(currency: currency, amount: amount))
            list.sort { $0.currency < $1.currency }
        }
        return list
    }

    // MARK: Words

    nonisolated static func stageTitle(_ stage: String) -> String {
        switch stage {
        case "lead": "Лид"
        case "negotiation": "Переговоры"
        case "active": "В работе"
        case "done": "Завершена"
        case "lost": "Не сложилась"
        default: stage
        }
    }

    /// "1 200 $ и 300 €": amounts side by side, never added.
    nonisolated static func amounts(_ list: [CurrencyAmount]) -> String {
        list.filter { $0.amount != 0 }.map { MoneyModel.money($0.amount, $0.currency) }.joined(separator: " и ")
    }

    /// "Ноябрь" for "2026-11".
    nonisolated static func monthTitle(_ month: String) -> String {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2,
              let d = Day.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 15))
        else { return month }
        let name = Words.monthName(d)
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "Acme · 4 000 $ · получено 1 500 $ · 2 шага".
    nonisolated static func dealNote(_ d: FreelanceDeal) -> String {
        var parts: [String] = []
        if let c = d.clientName, !c.isEmpty { parts.append(c) }
        if let v = d.value, let cur = d.currency { parts.append(MoneyModel.money(v, cur)) }
        let got = amounts(d.received)
        if !got.isEmpty { parts.append("получено " + got) }
        if d.openTasks > 0 { parts.append(Words.plural(d.openTasks, "шаг", "шага", "шагов")) }
        return parts.joined(separator: " · ")
    }

    /// An entry's line: its note, else whom it was from, else its kind.
    nonisolated static func entryTitle(_ e: FreelanceEntry) -> String {
        if !e.note.isEmpty { return e.note }
        if let c = e.clientName, !c.isEmpty { return c }
        return e.kind == "income" ? "Доход" : "Расход"
    }

    /// "+1 500 $", "−40 €".
    nonisolated static func signed(_ e: FreelanceEntry) -> String {
        (e.kind == "income" ? "+" : "\u{2212}") + MoneyModel.money(e.amount, e.currency)
    }

    /// A net that can fall below zero, with a true minus: "−40 $".
    nonisolated static func net(_ amount: Double, _ currency: String) -> String {
        let text = MoneyModel.money(abs(amount), currency)
        return amount < 0 ? "\u{2212}" + text : text
    }

    /// "доход 1 500 $ · расход 40 $" for one currency of a month.
    nonisolated static func totalNote(_ t: FreelanceTotal) -> String {
        var parts: [String] = []
        if t.income > 0 { parts.append("доход " + MoneyModel.money(t.income, t.currency)) }
        if t.expense > 0 { parts.append("расход " + MoneyModel.money(t.expense, t.currency)) }
        return parts.joined(separator: " · ")
    }

    /// An amount typed by hand ("1 500,5"), cut to its currency's decimals.
    nonisolated static func parse(_ text: String, currency: String) -> Double? {
        let clean = text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard let v = Double(clean), v > 0 else { return nil }
        let d = MoneyModel.defaultDecimals(currency)
        let scale = pow(10, Double(d))
        let cut = (v * scale).rounded() / scale
        return cut > 0 ? cut : nil
    }
}

extension FreelanceModel {
    /// A practice drawn for the design (-demo 1); the names are made up.
    nonisolated static let demoSnapshot = Snapshot(
        clients: [
            .init(id: "c1", name: "Nordwind GmbH", contact: "anna@nordwind.example", note: "", openDeals: 1,
                  income: [.init(currency: "EUR", amount: 6_400)]),
            .init(id: "c2", name: "Studio Pixel", contact: "", note: "", openDeals: 1,
                  income: [.init(currency: "USD", amount: 1_800)]),
            .init(id: "c3", name: "Kolesa", contact: "", note: "", openDeals: 0,
                  income: [.init(currency: "KZT", amount: 450_000)]),
        ],
        deals: [
            .init(id: "d1", clientId: "c2", clientName: "Studio Pixel", title: "Аудит AWS-аккаунта", stage: "lead",
                  value: 2_500, currency: "USD", startDate: nil, endDate: nil, note: "", openTasks: 1, received: []),
            .init(id: "d2", clientId: "c1", clientName: "Nordwind GmbH", title: "Миграция на EKS", stage: "active",
                  value: 9_600, currency: "EUR", startDate: "2026-09-15", endDate: "2026-12-20", note: "",
                  openTasks: 2, received: [.init(currency: "EUR", amount: 6_400)]),
            .init(id: "d3", clientId: "c3", clientName: "Kolesa", title: "Terraform-модули", stage: "done",
                  value: 450_000, currency: "KZT", startDate: "2026-08-01", endDate: "2026-09-10", note: "",
                  openTasks: 0, received: [.init(currency: "KZT", amount: 450_000)]),
        ],
        entries: [
            .init(id: "e1", kind: "income", date: "2026-11-05", amount: 3_200, currency: "EUR", clientId: "c1",
                  clientName: "Nordwind GmbH", dealId: "d2", dealTitle: "Миграция на EKS", note: "Второй этап"),
            .init(id: "e2", kind: "expense", date: "2026-11-03", amount: 40, currency: "USD", clientId: nil,
                  clientName: nil, dealId: nil, dealTitle: nil, note: "Upwork Connects"),
            .init(id: "e3", kind: "income", date: "2026-10-20", amount: 1_800, currency: "USD", clientId: "c2",
                  clientName: "Studio Pixel", dealId: nil, dealTitle: nil, note: ""),
            .init(id: "e4", kind: "income", date: "2026-10-02", amount: 3_200, currency: "EUR", clientId: "c1",
                  clientName: "Nordwind GmbH", dealId: "d2", dealTitle: "Миграция на EKS", note: "Первый этап"),
        ],
        months: [
            .init(month: "2026-11", entries: 2, totals: [
                .init(currency: "EUR", income: 3_200, expense: 0, net: 3_200, entries: 1),
                .init(currency: "USD", income: 0, expense: 40, net: -40, entries: 1),
            ]),
            .init(month: "2026-10", entries: 2, totals: [
                .init(currency: "EUR", income: 3_200, expense: 0, net: 3_200, entries: 1),
                .init(currency: "USD", income: 1_800, expense: 0, net: 1_800, entries: 1),
            ]),
            .init(month: "2026-09", entries: 1, totals: [
                .init(currency: "KZT", income: 450_000, expense: 0, net: 450_000, entries: 1),
            ]),
        ])

    nonisolated static let demoSteps: [String: [TaskItem]] = [
        "d1": [TaskItem(id: "s1", title: "Прислать оценку", area: "projects", due: "2026-11-11", nextStep: "",
                        note: "", status: "open", projectTitle: nil, goalTitle: nil)],
        "d2": [
            TaskItem(id: "s2", title: "Перенести staging", area: "projects", due: "2026-11-14", nextStep: "",
                     note: "", status: "open", projectTitle: nil, goalTitle: nil),
            TaskItem(id: "s3", title: "Счет за третий этап", area: "projects", due: "2026-11-30", nextStep: "",
                     note: "", status: "open", projectTitle: nil, goalTitle: nil),
            TaskItem(id: "s4", title: "Схема сети", area: "projects", due: nil, nextStep: "", note: "",
                     status: "done", projectTitle: nil, goalTitle: nil),
        ],
    ]
}
