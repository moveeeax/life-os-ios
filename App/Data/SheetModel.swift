import Observation
import SwiftUI

/// A record the input sheet proposes before writing: one row of "parsed".
struct Proposal: Identifiable {
    let id: String
    let kind: Kind
    var tint: Color
    var title: String
    var sub: String
    var value: String
    /// Written on "Записать"; the row's check turns it off.
    var on = true
    var accountId: String?
    var categoryId: String?
    var grams: Double?
    /// A money row's currency: the account's it goes to; nothing is ever
    /// converted.
    var currency: String?
    /// The parse named the account, so the currency is known: the account
    /// can change only to another in it. Otherwise any open account, and
    /// the currency follows the one chosen.
    var locked = false
}

/// The input sheet: the phrase, the kind, what the parse proposes, what was
/// written and how to take it back.
///
/// "Сам пойму" sends the phrase to the unified server parse (food, money,
/// tasks, water in one job; the three module parses on an older server); a
/// kind chosen by a chip runs its own parse only; water, a set and tape
/// measurements are read here (see `Parse`). Without network a phrase for
/// the server waits in the outbox as a parse that applies its own rows, when
/// the server can. Writing is in SheetSave.swift.
@MainActor
@Observable
final class SheetModel {
    var text = ""
    /// Called once a task from this sheet is written (the inbox thought it
    /// came from goes to the archive).
    @ObservationIgnored var onSaved: (() -> Void)?
    var kind: Kind
    var mode: SheetMode
    var rows: [Proposal] = []
    /// What went wrong: the phrase was not understood, or the write failed.
    var problem: (title: String, hint: String)?
    /// The kinds offered when the phrase was not understood.
    var suggest: [Kind] = []
    var saved: (title: String, sub: String)?
    var canUndo = false
    var saving = false

    @ObservationIgnored let shell: Shell
    @ObservationIgnored let parse: Parse
    /// The design's rows and words, no network (-demo 1).
    @ObservationIgnored var demo: Bool
    /// The screens to load again after a write or its undo.
    @ObservationIgnored let after: @MainActor (Set<Kind>) -> Void

    // What the rows came from, by row id.
    /// The meal a food row goes to: the clock's until one is chosen.
    var meal = FoodModel.order[2]
    @ObservationIgnored var foodLines: [String: FoodParseLine] = [:]
    @ObservationIgnored var moneyJob: String?
    @ObservationIgnored var moneyLines: [String: MoneyParseLine] = [:]
    @ObservationIgnored var taskJob: String?
    @ObservationIgnored var taskLines: [String: TaskParseLine] = [:]
    @ObservationIgnored var waterMl: Int?
    @ObservationIgnored var lift: (exercise: String, kg: Double, reps: Int)?
    @ObservationIgnored var tape: [String: Double]?
    /// How to take the last write back.
    @ObservationIgnored var undos: [Undo] = []
    @ObservationIgnored private var ticket = UUID()

    enum Undo {
        /// A call that deletes what was written (DELETE food/entries/{id}, ...).
        case call(method: String, path: String)
        /// Water taken back with a negative add.
        case water(ml: Int)
    }

    init(kind: Kind, mode: SheetMode, shell: Shell, meal: String? = nil, parse: Parse = Parse(),
         after: (@MainActor (Set<Kind>) -> Void)? = nil) {
        self.kind = kind
        self.mode = mode
        self.shell = shell
        self.parse = parse
        self.meal = FoodModel.order.first { $0.key == meal } ?? FoodModel.meal(at: shell.hour)
        demo = shell.demo
        self.after = after ?? { [weak shell] kinds in
            guard let shell, !shell.demo, shell.signedIn else { return }
            Task {
                if kinds.contains(.food) || kinds.contains(.water) { await shell.food.reload() }
                if kinds.contains(.spend) { await shell.money.reload() }
                if kinds.contains(.measure) { await shell.body.reload() }
                if kinds.contains(.task) { await shell.tasks.reload() }
                await shell.today.reload()
            }
        }
    }

    /// "Записать", "Записать обе", "Записать все": by the rows turned on.
    var saveTitle: String {
        switch rows.filter(\.on).count {
        case 0, 1: "Записать"
        case 2: "Записать обе"
        default: "Записать все"
        }
    }

    // MARK: Parsing

    /// The parse under way, kept to be cancelled when the sheet closes.
    @ObservationIgnored private var running: Task<Void, Never>?

    /// Parses the phrase in the background; a new one replaces the last.
    func start() {
        running?.cancel()
        running = Task { await submit() }
    }

    /// The sheet is gone: its parse stops polling the server.
    func stop() {
        running?.cancel()
        running = nil
        if mode == .parsing {
            ticket = UUID()
            mode = .empty
        }
    }

    func submit() async {
        let phrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // One parse at a time: a second would race the first for the rows.
        guard !phrase.isEmpty, mode != .parsing else { return }
        if demo {
            let d = Self.demo(.parsed, kind: kind, shell: shell)
            rows = d.rows
            problem = nil
            mode = .parsed
            return
        }
        clear()
        let ticket = UUID()
        self.ticket = ticket
        mode = .parsing
        // A spending row is locked to its account's currency: the accounts
        // come first, or a row on a tenge account could go to a dollar one.
        let accounts: Task<Void, Never>? = (kind == .auto || kind == .spend) && shell.money.accounts.isEmpty
            ? Task { await shell.money.reload() } : nil
        let date = Day.string()
        var why: String?

        switch kind {
        case .auto:
            let p = await parse.all(phrase, meal: meal.key, date: shell.food.date)
            await accounts?.value
            guard ticket == self.ticket else { return }
            if let m = p.money { addMoney(m) }
            addFood(p.food)
            if let t = p.tasks { addTasks(t) }
            if let ml = p.water { addWater(ml) }
            if rows.isEmpty && p.offline && queue(phrase, kind: .auto, date: date) { return }
            // Nothing came and every parse failed: say why, not "not understood".
            if rows.isEmpty && p.failed { why = p.problems.first }
        case .food:
            do {
                let lines = try await parse.food(phrase, meal: meal.key, date: shell.food.date)
                guard ticket == self.ticket else { return }
                addFood(lines)
            } catch { why = Parse.words(error) }
        case .spend:
            do {
                let job = try await parse.money(phrase, date: date)
                await accounts?.value
                guard ticket == self.ticket else { return }
                addMoney(job)
            } catch LifeOS.Failure.transport where queue(phrase, kind: .spend, date: date) {
                return
            } catch { why = Parse.words(error) }
        case .task:
            do {
                let job = try await parse.task(phrase, date: date)
                guard ticket == self.ticket else { return }
                addTasks(job)
            } catch LifeOS.Failure.transport where queue(phrase, kind: .task, date: date) {
                return
            } catch { why = Parse.words(error) }
        case .water:
            if let ml = Parse.water(phrase) { addWater(ml) }
        case .set:
            if let s = Parse.set(phrase) {
                switch exercise(named: s.name) {
                case .success(let row): addSet(row, kg: s.kg, reps: s.reps)
                case .failure(let p): problem = p.words
                }
            }
        case .measure:
            if let m = Parse.measure(phrase) { addTape(m) }
        }
        guard ticket == self.ticket else { return }

        if rows.isEmpty {
            if problem == nil {
                if let why {
                    problem = ("Не получилось разобрать", why)
                } else {
                    problem = Words.parseFailure(kind, text: phrase)
                    suggest = [.set, .task]
                }
            }
            mode = .error
        } else {
            mode = .parsed
        }
    }

    /// A scanned barcode: one serving of the product to the chosen meal.
    func scan(code: String) async {
        switch await shell.food.scan(code: code, meal: meal.key) {
        case .added(let name):
            problem = nil
            rows = []
            canUndo = false
            undos = []
            saved = ("Записано: \(name)", "В \(meal.title.lowercased()); граммы можно поправить в дневнике")
            mode = .saved
        case .problem(let text):
            problem = (text, "Можно сказать словами или отсканировать еще раз")
            suggest = []
            mode = .error
        }
    }

    /// No network: the phrase waits in the outbox as a parse that applies its
    /// own rows (`apply: true`), when the server's parses can. False when they
    /// cannot, and the sheet says the network is needed.
    private func queue(_ phrase: String, kind: Kind, date: String) -> Bool {
        guard let write = Self.queued(phrase, kind: kind, date: date, meal: meal.key, foodDate: shell.food.date,
                                      account: Self.queueAccount(shell.money.accounts)),
              Parse.applies else { return false }
        shell.link.outbox.send(write)
        if kind == .task { onSaved?() }
        rows = []
        problem = nil
        saved = ("Отправится, когда будет сеть", "Сервер сам разберет и запишет: «\(phrase)»")
        canUndo = false
        undos = []
        mode = .saved
        return true
    }

    /// The parse to queue for a kind: POST parse for "Сам пойму", the
    /// module's own for a spend or a task; nil for kinds read here.
    nonisolated static func queued(_ phrase: String, kind: Kind, date: String, meal: String, foodDate: String,
                                   account: String?) -> Write? {
        switch kind {
        case .auto:
            var json: [String: Any] = ["text": phrase, "meal": meal, "date": foodDate, "tz": Day.zone, "apply": true]
            if let account { json["account_id"] = account }
            return Write("POST", "parse", json: json)
        case .spend:
            var json: [String: Any] = ["text": phrase, "hint_date": date, "apply": true]
            if let account { json["account_id"] = account }
            return Write("POST", "money/parse", query: ["tz": Day.zone], json: json)
        case .task:
            return Write("POST", "tasks/parse", query: ["tz": Day.zone],
                         json: ["text": phrase, "hint_date": date, "apply": true])
        default:
            return nil
        }
    }

    /// The account a queued spend goes on: the only open one, else none and
    /// the server picks by the parse (or leaves it pending in the inbox).
    nonisolated static func queueAccount(_ accounts: [MoneyAccount]) -> String? {
        let open = accounts.filter { !$0.archived }
        return open.count == 1 ? open[0].id : nil
    }

    /// A chip or a suggested kind: the phrase is parsed again as that kind.
    /// Another meal for the rows: rows already read are read again for it.
    func choose(meal key: String) {
        guard let m = FoodModel.order.first(where: { $0.key == key }), m.key != meal.key else { return }
        meal = m
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, mode == .parsed || mode == .error else { return }
        start()
    }

    func choose(_ k: Kind) {
        kind = k
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, mode == .parsed || mode == .error else { return }
        start()
    }

    /// The microphone could not start.
    func micFailed(_ error: Error) {
        clear()
        problem = switch error {
        case Dictation.Failure.denied:
            ("Нет доступа к микрофону", "Разреши микрофон и распознавание речи в Настройках или напиши текстом.")
        default:
            ("Голос сейчас недоступен", "Распознавание речи не запустилось. Напиши текстом.")
        }
        mode = .error
    }

    // MARK: Editing the rows

    func toggle(_ id: Proposal.ID) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[i].on.toggle()
    }

    /// Another account for a money row: in the row's currency when the
    /// parse named the account, else any open one (the amount is never
    /// converted; it is labelled by the account that books it).
    func setAccount(_ account: String, for id: Proposal.ID) {
        guard let i = rows.firstIndex(where: { $0.id == id }), let line = moneyLines[id],
              accounts(for: id).contains(where: { $0.id == account }) else { return }
        rows[i] = moneyRow(id, line, account: account, category: rows[i].categoryId, on: rows[i].on,
                           locked: rows[i].locked)
        problem = nil
    }

    func setCategory(_ category: String, for id: Proposal.ID) {
        guard let i = rows.firstIndex(where: { $0.id == id }), let line = moneyLines[id] else { return }
        rows[i] = moneyRow(id, line, account: rows[i].accountId, category: category, on: rows[i].on,
                           locked: rows[i].locked)
        problem = nil
    }

    /// The accounts a money row can go to: open ones, in its currency when
    /// the parse named the account.
    func accounts(for id: Proposal.ID) -> [MoneyAccount] {
        guard let row = rows.first(where: { $0.id == id }) else { return [] }
        return Self.choices(row.locked ? row.currency : nil, shell.money.openAccounts)
    }

    /// The amount's currency is known only through an account; without one
    /// the sheet does not guess.
    ///
    /// The account the parse named, when it is one of the open accounts.
    /// `amount` is in that account's currency (the server's parse prompt,
    /// life-os-cpp deploy/money-llm-configmap.yaml, rule 3); the receipt's
    /// currency is the receipt's own and never says the amount's. An
    /// archived or unknown account counts as none.
    nonisolated static func parsedAccount(_ line: MoneyParseLine, open: [MoneyAccount]) -> MoneyAccount? {
        line.accountId.flatMap { id in open.first { $0.id == id } }
    }

    /// The account a money row starts with: the one the parse named, else
    /// the first open card (or first open account) only when all open
    /// accounts share one currency, since then the amount's currency is
    /// known anyway. Otherwise none, and "Записать" asks for one.
    nonisolated static func preselected(_ line: MoneyParseLine, open: [MoneyAccount]) -> MoneyAccount? {
        if let named = parsedAccount(line, open: open) { return named }
        guard Set(open.map(\.currency)).count == 1 else { return nil }
        return open.first { $0.kind == "card" } ?? open.first
    }

    /// The open accounts in a currency (all of them when it is unknown);
    /// card accounts first.
    nonisolated static func choices(_ currency: String?, _ open: [MoneyAccount]) -> [MoneyAccount] {
        let same = open.filter { currency == nil || $0.currency == currency }
        return same.filter { $0.kind == "card" } + same.filter { $0.kind != "card" }
    }

    /// The grams of a food row; its numbers follow in proportion.
    func setGrams(_ grams: Double, for id: Proposal.ID) {
        guard let i = rows.firstIndex(where: { $0.id == id }), let line = foodLines[id], grams > 0 else { return }
        rows[i] = foodRow(id, line, grams: grams, on: rows[i].on)
    }

    /// The categories a money row can take: of its kind (expense or income).
    func categories(for id: Proposal.ID) -> [MoneyCategory] {
        shell.money.categories(of: moneyLines[id]?.type ?? "expense")
    }

    // MARK: Rows

    func clear() {
        rows = []
        problem = nil
        suggest = []
        saved = nil
        canUndo = false
        foodLines = [:]
        moneyJob = nil
        moneyLines = [:]
        taskJob = nil
        taskLines = [:]
        waterMl = nil
        lift = nil
        tape = nil
    }

    private func addFood(_ lines: [FoodParseLine]) {
        for (i, line) in lines.enumerated() {
            let id = "food-\(i)"
            foodLines[id] = line
            rows.append(foodRow(id, line, grams: line.grams, on: true))
        }
    }

    private func addMoney(_ job: (id: String, lines: [MoneyParseLine])) {
        guard !job.lines.isEmpty else { return }
        moneyJob = job.id
        for (i, line) in job.lines.enumerated() {
            let id = "money-\(i)"
            moneyLines[id] = line
            let open = shell.money.openAccounts
            let named = Self.parsedAccount(line, open: open)
            rows.append(moneyRow(id, line, account: Self.preselected(line, open: open)?.id,
                                 category: line.categoryId, on: true, locked: named != nil))
        }
    }

    private func addTasks(_ job: (id: String, lines: [TaskParseLine])) {
        guard !job.lines.isEmpty else { return }
        taskJob = job.id
        for (i, line) in job.lines.enumerated() {
            let id = "task-\(i)"
            taskLines[id] = line
            rows.append(Proposal(id: id, kind: .task, tint: Kind.task.tint, title: "Задача · " + line.title,
                                 sub: line.due.map { Words.dayLabel($0) } ?? "без срока", value: ""))
        }
    }

    private func addWater(_ ml: Int) {
        waterMl = ml
        rows = [Proposal(id: "water", kind: .water, tint: Kind.water.tint, title: "Вода", sub: "сегодня",
                         value: "\(Num.int(ml)) мл")]
    }

    private func addSet(_ row: WorkoutModel.Row, kg: Double, reps: Int) {
        lift = (row.id, kg, reps)
        rows = [Proposal(id: "set", kind: .set, tint: Kind.set.tint, title: "Подход · " + row.title,
                         sub: "в начатую тренировку", value: "\(Num.trim(kg)) × \(reps)")]
    }

    private func addTape(_ values: [String: Double]) {
        tape = values
        rows = [Proposal(id: "measure", kind: .measure, tint: Kind.measure.tint,
                         title: "Замер · " + Self.girths(values), sub: "сегодня", value: "")]
    }

    func foodRow(_ id: String, _ line: FoodParseLine, grams: Double, on: Bool) -> Proposal {
        let k = line.grams > 0 ? grams / line.grams : 1
        let approx = line.estimated ? "≈ " : ""
        return Proposal(id: id, kind: .food, tint: Kind.food.tint, title: meal.title + " · " + line.name,
                        sub: "\(approx)\(Num.int(Int((line.proteinG * k).rounded()))) г белка · \(Num.trim(grams)) г",
                        value: "\(approx)\(Num.int(Int((line.kcal * k).rounded()))) ккал",
                        on: on, grams: grams)
    }

    func moneyRow(_ id: String, _ line: MoneyParseLine, account: String?, category: String?, on: Bool,
                  locked: Bool) -> Proposal {
        let acc = account.flatMap { a in shell.money.accounts.first { $0.id == a } }
        let currency = acc?.currency
        let cat = category.flatMap { c in shell.money.categoryList.first { $0.id == c } }
        let head = line.type == "income" ? "Доход" : "Трата"
        let title = [head, cat?.name ?? (category == nil ? "Без категории" : nil), acc?.name]
            .compactMap { $0 }.joined(separator: " · ")
        var sub = Words.dayLabel(line.date) + (line.time.map { ", " + Day.clock($0) } ?? "")
        if let a = line.receiptAmount, let c = line.receiptCurrency {
            sub += " · чек " + MoneyModel.money(a, c)
        }
        // No account yet: the number without a currency sign.
        let amount = currency.map { MoneyModel.money(line.amount, $0) }
            ?? MoneyModel.money(line.amount, "").trimmingCharacters(in: .whitespaces) + " счет?"
        return Proposal(id: id, kind: .spend, tint: Kind.spend.tint, title: title, sub: sub,
                        value: (line.type == "income" ? "+" : "") + amount,
                        on: on, accountId: account, categoryId: category, currency: currency, locked: locked)
    }

    /// "талия 84, грудь 102" in the order of the tape form.
    static func girths(_ values: [String: Double]) -> String {
        let words = [("waist_cm", "талия"), ("chest_cm", "грудь"), ("hips_cm", "бедра"), ("neck_cm", "шея"),
                     ("arm_cm", "рука"), ("thigh_cm", "бедро")]
        return words.compactMap { key, word in values[key].map { "\(word) \(Num.trim($0))" } }
            .joined(separator: ", ")
    }

    // MARK: A set

    struct SetProblem: Error {
        let words: (title: String, hint: String)
    }

    /// The exercise of the running workout whose name has a word of the
    /// phrase in it (case aside).
    func exercise(named name: String) -> Result<WorkoutModel.Row, SetProblem> {
        guard shell.training.running else {
            return .failure(SetProblem(words: ("Не получилось записать", "Нет начатой тренировки. Начни ее на вкладке Тело.")))
        }
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 3 }
        if let row = shell.training.exercises.first(where: { r in
            let title = r.title.lowercased()
            return words.contains { title.contains($0) }
        }) {
            return .success(row)
        }
        return .failure(SetProblem(words: ("Не получилось записать", "В тренировке нет упражнения «\(name)».")))
    }

    // MARK: The design

    /// The sheet as the design draws it (-sheet parsed|error|saved with
    /// -demo 1): a spend of 2 400 ₸ and a snack of ≈ 420 kcal.
    static func demo(_ mode: SheetMode, kind: Kind, shell: Shell) -> SheetModel {
        let m = SheetModel(kind: kind, mode: mode, shell: shell)
        m.demo = true
        switch mode {
        case .empty, .parsing:
            break
        case .parsed, .saved:
            m.text = "кофе с сырником 2400"
            m.rows = [
                Proposal(id: "money-0", kind: .spend, tint: Palette.money, title: "Трата · Кафе · Kaspi",
                         sub: "сегодня, 13:20", value: "2 400 ₸", accountId: "kaspi", categoryId: "cafe",
                         currency: "KZT", locked: true),
                Proposal(id: "food-0", kind: .food, tint: Palette.food, title: "Перекус · капучино, сырник",
                         sub: "≈ 22 г белка", value: "≈ 420 ккал", grams: 300),
            ]
            if mode == .saved {
                m.saved = ("Записано: 2 записи", "Кафе 2\u{202F}400 ₸ · еда 1\u{202F}660 ккал")
                m.canUndo = true
            }
        case .error:
            m.text = "вчера 3 подхода по"
            m.problem = Words.parseFailure(kind == .auto ? .set : kind, text: m.text)
            m.suggest = [.set, .task]
        }
        return m
    }
}
