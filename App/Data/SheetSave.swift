import Foundation

/// Writing what the sheet proposes, and taking it back
/// (life-os-cpp/docs/openapi.yaml):
///
/// - food: POST food/entries/batch {entries}; back by DELETE food/entries/{id}.
///   Without network each entry waits in the outbox (POST food/entries) and
///   cannot be taken back from here.
/// - money: POST money/parse/{id}/accept {lines} (pending rows, each with an
///   account), then POST money/transactions/{id}/confirm for each; back by
///   DELETE money/transactions/{id}.
/// - tasks: POST tasks/parse/{id}/accept {lines}; back by DELETE tasks/items/{id}.
/// - water: FoodModel.addWater(ml:), back by the same amount taken off.
/// - a set: WorkoutModel.log into the running workout; not taken back here.
/// - tape: POST fitness/measurements; back by DELETE fitness/measurements/{id};
///   without network it waits in the outbox.
extension SheetModel {
    func save() async {
        let on = rows.filter(\.on)
        guard !saving, !on.isEmpty else { return }
        if demo {
            saved = ("Записано: \(Words.records(on.count))", "Кафе 2\u{202F}400 ₸ · еда 1\u{202F}660 ккал")
            canUndo = true
            mode = .saved
            return
        }
        // A ledger row needs an account and a category of its kind.
        for r in on where r.kind == .spend {
            if r.accountId == nil {
                problem = ("Нет счета", "Коснись строки траты и выбери счет, или заведи счет на сайте.")
                return
            }
            if r.categoryId == nil {
                problem = ("Нет категории", "Коснись строки траты и выбери категорию.")
                return
            }
        }

        saving = true
        defer { saving = false }
        problem = nil
        undos = []
        var count = 0
        var parts: [String] = []
        var failures: [String] = []
        /// Written, but with something left to do.
        var notes: [String] = []
        var undoable = true
        var touched: Set<Kind> = []

        // Food
        let food = on.filter { $0.kind == .food }
        if !food.isEmpty {
            let date = shell.food.date
            let entries = food.compactMap { r in foodLines[r.id].map { entry($0, grams: r.grams ?? $0.grams, date: date) } }
            let kcal = food.compactMap { r in foodLines[r.id].map { scaled($0, r.grams).kcal } }.reduce(0, +)
            do {
                let ids = try await created("POST", "food/entries/batch", ["entries": entries.map(\.json)])
                undos += ids.map { .call(method: "DELETE", path: "food/entries/\($0)") }
                count += entries.count
                parts.append("еда \(Num.int(Int(kcal.rounded()))) ккал")
                touched.insert(.food)
            } catch LifeOS.Failure.transport {
                Link.shared.lost()
                for e in entries {
                    Link.shared.outbox.send(Write("POST", "food/entries", json: e.json, effect: e.effect))
                }
                undoable = false
                count += entries.count
                parts.append("еда \(Num.int(Int(kcal.rounded()))) ккал")
                touched.insert(.food)
            } catch {
                failures.append(Parse.words(error))
            }
        }

        // Money
        let money = on.filter { $0.kind == .spend }
        if let job = moneyJob, !money.isEmpty {
            let lines = money.compactMap { r in
                moneyLines[r.id].map { Self.ledgerLine($0, account: r.accountId ?? "", category: r.categoryId, phrase: text) }
            }
            do {
                let ids = try await created("POST", "money/parse/\(job)/accept", ["lines": lines])
                // Accepted rows are pending until confirmed; one left pending
                // waits in the site's inbox, and the sheet says so.
                var pending = 0
                for id in ids {
                    do { _ = try await parse.call("POST", "money/transactions/\(id)/confirm", [:], nil) }
                    catch { pending += 1 }
                }
                if pending > 0 {
                    notes.append(Words.plural(pending, "трата ждет", "траты ждут", "трат ждут")
                                    + " подтверждения на сайте")
                }
                undos += ids.map { .call(method: "DELETE", path: "money/transactions/\($0)") }
                count += ids.count
                parts += money.map { r in
                    let cat = r.categoryId.flatMap { c in shell.money.categoryList.first { $0.id == c }?.name }
                    return [cat, r.value].compactMap { $0 }.joined(separator: " ")
                }
                touched.insert(.spend)
            } catch {
                failures.append(Parse.words(error))
            }
        }

        // Tasks
        let tasks = on.filter { $0.kind == .task }
        if let job = taskJob, !tasks.isEmpty {
            let lines: [[String: Any]] = tasks.compactMap { r in
                taskLines[r.id].map { l in
                    var j: [String: Any] = ["title": l.title, "area": l.area]
                    if let e = l.effort { j["effort"] = e }
                    if let d = l.due { j["due"] = d }
                    if let s = l.nextStep, !s.isEmpty { j["next_step"] = s }
                    return j
                }
            }
            do {
                let ids = try await created("POST", "tasks/parse/\(job)/accept", ["lines": lines])
                undos += ids.map { .call(method: "DELETE", path: "tasks/items/\($0)") }
                count += ids.count
                parts.append(ids.count == 1 ? "задача" : Words.plural(ids.count, "задача", "задачи", "задач"))
                touched.insert(.task)
            } catch {
                failures.append(Parse.words(error))
            }
        }

        // Water
        if let ml = waterMl, on.contains(where: { $0.kind == .water }) {
            if shell.food.phase == .shown {
                shell.food.addWater(ml: ml)
                undos.append(.water(ml: ml))
                count += 1
                parts.append("вода \(Num.int(ml)) мл")
            } else {
                failures.append("Дневник еды еще загружается. Попробуй через секунду.")
            }
        }

        // A set
        if let lift, on.contains(where: { $0.kind == .set }) {
            shell.training.log(exercise: lift.exercise, weightKg: lift.kg, reps: lift.reps)
            undoable = false
            count += 1
            parts.append(rows.first { $0.kind == .set }?.value ?? "подход")
        }

        // Tape
        if let tape, on.contains(where: { $0.kind == .measure }) {
            let date = Day.string()
            var json: [String: Any] = ["date": date]
            for (k, v) in tape { json[k] = v }
            do {
                let data = try await parse.call("POST", "fitness/measurements", [:],
                                                try JSONSerialization.data(withJSONObject: json))
                let id = try Wire.decode(Created.self, from: data).id
                undos.append(.call(method: "DELETE", path: "fitness/measurements/\(id)"))
                count += 1
                parts.append("замер")
                touched.insert(.measure)
            } catch LifeOS.Failure.transport {
                Link.shared.lost()
                Link.shared.outbox.send(Write("POST", "fitness/measurements", json: json,
                                              effect: .measurement(date: date, values: tape)))
                undoable = false
                count += 1
                parts.append("замер")
                touched.insert(.measure)
            } catch {
                failures.append(Parse.words(error))
            }
        }

        guard count > 0 else {
            problem = ("Не получилось записать", failures.first ?? "Попробуй еще раз.")
            return
        }
        var sub = parts.joined(separator: " · ")
        if !notes.isEmpty { sub += " · " + notes.joined(separator: " · ") }
        if !failures.isEmpty { sub += " · не записано: " + failures.joined(separator: "; ") }
        saved = ("Записано: \(Words.records(count))", sub)
        canUndo = undoable && !undos.isEmpty
        mode = .saved
        if touched.contains(.task) { onSaved?(); onSaved = nil }
        after(touched)
    }

    /// Takes the last write back and opens the sheet empty again.
    func undo() async {
        guard canUndo, !saving else { return }
        saving = true
        defer { saving = false }
        var touched: Set<Kind> = []
        var left: [Undo] = []
        var failure: String?
        for u in undos {
            switch u {
            case let .call(method, path):
                do {
                    _ = try await parse.call(method, path, [:], nil)
                } catch LifeOS.Failure.transport {
                    Link.shared.outbox.send(Write(method, path))
                } catch LifeOS.Failure.api(404, _, _) where method == "DELETE" {
                    // Already gone (taken back elsewhere): nothing left to undo.
                } catch {
                    left.append(u)
                    failure = failure ?? Parse.words(error)
                }
                if path.hasPrefix("food") { touched.insert(.food) }
                if path.hasPrefix("money") { touched.insert(.spend) }
                if path.hasPrefix("fitness") { touched.insert(.measure) }
                if path.hasPrefix("tasks") { touched.insert(.task) }
            case let .water(ml):
                shell.food.addWater(ml: -ml)
            }
        }
        undos = left
        if let failure {
            // Some of it stays: the saved card stays, with what went wrong.
            saved = ("Отменено не все", failure)
            after(touched)
            return
        }
        clear()
        text = ""
        mode = .empty
        after(touched)
    }

    // MARK: Inside

    /// A diary entry as POST food/entries/batch takes it (FoodEntryInput):
    /// by the product and grams when the parse matched one, else by name and
    /// numbers (an estimate).
    private func entry(_ line: FoodParseLine, grams: Double, date: String) -> (json: [String: Any], effect: Effect) {
        let s = scaled(line, grams)
        var json: [String: Any] = ["date": date, "meal": meal.key, "grams": grams]
        if let item = line.itemId {
            json["item_id"] = item
        } else {
            json["name"] = line.name
            json["kcal"] = s.kcal
            json["protein_g"] = s.protein
            json["fat_g"] = s.fat
            json["carbs_g"] = s.carbs
        }
        return (json, .foodEntry(date: date, meal: meal.key, name: line.name, kcal: s.kcal, proteinG: s.protein,
                                fatG: s.fat, carbsG: s.carbs))
    }

    private func scaled(_ line: FoodParseLine, _ grams: Double?) -> (kcal: Double, protein: Double, fat: Double, carbs: Double) {
        let k = line.grams > 0 ? (grams ?? line.grams) / line.grams : 1
        func r(_ x: Double) -> Double { (x * k * 10).rounded() / 10 }
        return (r(line.kcal), r(line.proteinG), r(line.fatG), r(line.carbsG))
    }

    /// A line of POST money/parse/{id}/accept (MoneyTransactionInput): the
    /// amount as parsed, in the account's currency; what the receipt said
    /// goes along as it came. The name falls back to the merchant, then to
    /// the phrase, cut to the API's 200 characters.
    nonisolated static func ledgerLine(_ l: MoneyParseLine, account: String, category: String?,
                                       phrase: String) -> [String: Any] {
        let name = l.name.isEmpty ? (l.merchant.isEmpty ? phrase : l.merchant) : l.name
        var j: [String: Any] = [
            "type": l.type, "date": l.date, "account_id": account, "amount": l.amount,
            "merchant": String(l.merchant.prefix(200)), "source": "text", "name": String(name.prefix(200)),
        ]
        if let t = l.time { j["time"] = t }
        if let c = category { j["category_id"] = c }
        if let a = l.receiptAmount { j["receipt_amount"] = a }
        if let c = l.receiptCurrency { j["receipt_currency"] = c }
        if let f = l.fxNote, !f.isEmpty { j["fx_note"] = String(f.prefix(200)) }
        if let n = l.note, !n.isEmpty { j["note"] = String(n.prefix(2000)) }
        return j
    }

    /// A call whose answer is `{data: [{id, ...}]}`: the ids made.
    private func created(_ method: String, _ path: String, _ json: [String: Any]) async throws -> [String] {
        let data = try await parse.call(method, path, [:], try JSONSerialization.data(withJSONObject: json))
        return try Wire.decode([Created].self, from: data).map(\.id)
    }
}
