import Foundation

/// A phrase of the input sheet into records: food, money and tasks by the
/// server's parse jobs (POST, then GET every `poll` until the job is done or
/// failed, or `deadline` passes), a set, water and tape measurements here.
///
/// `call` is the way to the API, injected so tests never reach the network.
/// "Сам пойму" (`all`) is one job of the unified parse (POST parse), which
/// reads food, spends, tasks and water from the phrase at once. A server
/// without that route (404) gets the three module parses at once instead;
/// each module keeps at most three open parses per person (429
/// too_many_parses). A kind chosen by a chip runs its own parse alone.
@MainActor
struct Parse {
    typealias Call = @MainActor (_ method: String, _ path: String, _ query: [String: String], _ body: Data?)
        async throws -> Data

    enum Failure: Error, Equatable {
        /// The job failed; the server's code and message.
        case failed(String)
        /// The job was still open at the deadline.
        case timeout
        /// Three parses are open already (429 too_many_parses).
        case busy
    }

    /// What the three parses gave; a parse that failed leaves its part empty
    /// and says why in `problems`.
    struct Parsed {
        var food: [FoodParseLine] = []
        var money: (id: String, lines: [MoneyParseLine])?
        var tasks: (id: String, lines: [TaskParseLine])?
        var water: Int?
        var problems: [String] = []
        /// No part came back: the sheet says why.
        var failed = false
        /// A part failed for lack of network.
        var offline = false
    }

    /// The server's parses apply their own rows (`apply: true`), so a phrase
    /// typed without network can wait in the outbox. Learned from the jobs
    /// the server answers with; kept on the device.
    static var applies: Bool {
        get { UserDefaults.standard.bool(forKey: "parse-applies") }
        set { UserDefaults.standard.set(newValue, forKey: "parse-applies") }
    }

    var call: Call = { try await LifeOS.shared.call($0, $1, query: $2, body: $3) }
    var poll: Duration = .seconds(1)
    var deadline: Duration = .seconds(45)

    // MARK: On the server

    /// POST food/parse {text, meal, date}: the lines to confirm with POST
    /// food/entries/batch.
    func food(_ text: String, meal: String, date: String) async throws -> [FoodParseLine] {
        let job = try await run("food/parse", query: [:], json: ["text": text, "meal": meal, "date": date],
                                as: FoodParseJob.self)
        return job.result ?? []
    }

    /// POST money/parse?tz {text, hint_date}: the job (for its accept) and
    /// its lines.
    func money(_ text: String, date: String) async throws -> (id: String, lines: [MoneyParseLine]) {
        let job = try await run("money/parse", query: ["tz": Day.zone], json: ["text": text, "hint_date": date],
                                as: MoneyParseJob.self)
        return (job.id, job.result ?? [])
    }

    /// POST tasks/parse?tz {text, hint_date}: the job (for its accept) and
    /// its draft lines.
    func task(_ text: String, date: String) async throws -> (id: String, lines: [TaskParseLine]) {
        let job = try await run("tasks/parse", query: ["tz": Day.zone], json: ["text": text, "hint_date": date],
                                as: TaskParseJob.self)
        return (job.id, job.result ?? [])
    }

    /// POST parse {text, meal, date, tz}: every kind of the phrase in one job;
    /// on a server without the route, the three module parses at once.
    func all(_ text: String, meal: String, date: String) async -> Parsed {
        do {
            let job = try await run("parse", query: [:],
                                    json: ["text": text, "meal": meal, "date": date, "tz": Day.zone],
                                    as: UnifiedParseJob.self)
            return Self.parsed(job)
        } catch LifeOS.Failure.api(404, _, _) {
            return await three(text, meal: meal, date: date)
        } catch {
            var out = Parsed(problems: [Self.words(error)], failed: true)
            if case LifeOS.Failure.transport = error { out.offline = true }
            return out
        }
    }

    /// The rows of a unified job as the sheet takes them.
    nonisolated static func parsed(_ job: UnifiedParseJob) -> Parsed {
        guard let r = job.result else { return Parsed(failed: true) }
        var out = Parsed(food: r.food, water: r.water?.ml)
        if let id = r.jobs.money, !r.money.isEmpty { out.money = (id, r.money) }
        if let id = r.jobs.tasks, !r.tasks.isEmpty { out.tasks = (id, r.tasks) }
        return out
    }

    /// The three at once; one failing does not drop the others.
    private func three(_ text: String, meal: String, date: String) async -> Parsed {
        // Child tasks, so the sheet's cancel reaches the three polls.
        async let f = Self.caught { try await self.food(text, meal: meal, date: date) }
        async let m = Self.caught { try await self.money(text, date: date) }
        async let t = Self.caught { try await self.task(text, date: date) }
        var out = Parsed()
        var errors: [Error] = []
        switch await f { case let .success(v): out.food = v; case let .failure(e): errors.append(e) }
        switch await m { case let .success(v): out.money = v; case let .failure(e): errors.append(e) }
        switch await t { case let .success(v): out.tasks = v; case let .failure(e): errors.append(e) }
        out.problems = errors.map(Self.words)
        out.failed = errors.count == 3
        out.offline = errors.contains { if case LifeOS.Failure.transport = $0 { true } else { false } }
        return out
    }

    /// An async throwing call as a result, to await three of them apart.
    private static func caught<T>(_ work: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private func run<J: JobState>(_ path: String, query: [String: String], json: [String: Any],
                                  as: J.Type) async throws -> J {
        let start = ContinuousClock.now
        do {
            let body = try JSONSerialization.data(withJSONObject: json)
            let queued = try Wire.decode(Queued.self, from: try await call("POST", path, query, body))
            while true {
                let job = try Wire.decode(J.self, from: try await call("GET", "\(path)/\(queued.id)", [:], nil))
                if job.apply != nil, !Self.applies { Self.applies = true }
                switch job.status {
                case "done": return job
                case "failed": throw Failure.failed(job.error ?? "failed")
                default: break
                }
                if ContinuousClock.now - start >= deadline { throw Failure.timeout }
                try await Task.sleep(for: poll)
            }
        } catch let LifeOS.Failure.api(status, code, _) where status == 429 && code == "too_many_parses" {
            throw Failure.busy
        }
    }

    /// Why a parse gave nothing, in a line for the sheet.
    nonisolated static func words(_ error: Error) -> String {
        switch error {
        case Failure.busy: return "Уже идут три разбора. Подожди несколько секунд и попробуй снова."
        case Failure.timeout: return "Разбор думает слишком долго. Попробуй еще раз."
        case Failure.failed(let why) where why.hasPrefix("not_configured"):
            return "Разбор текста на сервере не настроен."
        case Failure.failed: return "Сервер не смог разобрать фразу."
        case LifeOS.Failure.transport: return "Нет сети. Попробуй, когда появится."
        case LifeOS.Failure.signedOut: return "Нужно войти заново."
        case let LifeOS.Failure.api(status, _, message) where status == 404:
            return message.isEmpty ? "Раздел выключен на сайте." : message
        case let LifeOS.Failure.api(_, code, message): return message.isEmpty ? code : message
        default: return "Не получилось разобрать фразу."
        }
    }

    // MARK: Here

    /// "присед 80 на 8", "присед 80 x 8", "присед 82,5×8": the exercise as
    /// written, the weight and the reps.
    nonisolated static func set(_ text: String) -> (name: String, kg: Double, reps: Int)? {
        let pattern = #"^\s*(\D+?)\s+(\d+(?:[.,]\d+)?)\s*(?:кг)?\s*(?:на|x|х|×|\*)\s*(\d+)\s*(?:раз|повтор[а-я]*)?\s*$"#
        guard let g = groups(pattern, in: text), g.count == 3,
              let kg = number(g[1]), let reps = Int(g[2]), reps > 0 else { return nil }
        let name = g[0].trimmingCharacters(in: .whitespaces).lowercased()
        return name.isEmpty ? nil : (name, kg, reps)
    }

    /// Millilitres: "стакан" 250, "2 стакана" 500, "литр" 1000, "пол-литра"
    /// 500, "300" or "300 мл" 300; a bare number under 50 counts glasses.
    nonisolated static func water(_ text: String) -> Int? {
        let t = text.lowercased().replacingOccurrences(of: "ё", with: "е").trimmingCharacters(in: .whitespaces)
        let n = groups(#"(\d+(?:[.,]\d+)?)"#, in: t).flatMap { number($0[0]) }
        let ml: Double?
        let liters = t.contains("литр") || t.hasSuffix(" л") || t.hasSuffix("л") && n != nil
        if t.contains("пол-литр") || t.contains("пол литр") || t.contains("поллитр") {
            ml = 500
        } else if t.contains("полтор") {
            // "полтора литра" 1500, "полтора стакана" 375.
            ml = t.contains("стакан") ? 375 : 1500
        } else if t.contains("мл"), let n {
            // "стакан 300 мл": the millilitres say it, not the glass.
            ml = n
        } else if liters {
            ml = (n ?? 1) * 1000
        } else if t.contains("стакан") {
            ml = (n ?? 1).rounded() * 250
        } else if groups(#"^(\d+(?:[.,]\d+)?)$"#, in: t) != nil, let n {
            // A whole number under 50 counts glasses; "0,5" or "1,5" is litres.
            if n >= 50 { ml = n } else if n != n.rounded() && n < 5 { ml = n * 1000 } else { ml = n.rounded() * 250 }
        } else {
            ml = nil
        }
        guard let ml, ml > 0, ml <= 5000 else { return nil }
        return Int(ml.rounded())
    }

    /// "талия 84 грудь 102" into the girths of POST fitness/measurements:
    /// талия waist, грудь chest, бедра hips, шея neck, рука arm, бедро thigh.
    nonisolated static func measure(_ text: String) -> [String: Double]? {
        let t = text.lowercased().replacingOccurrences(of: "ё", with: "е")
        guard let re = try? NSRegularExpression(pattern: #"([а-я]+)\s*[:=]?\s*(\d+(?:[.,]\d+)?)"#) else { return nil }
        var out: [String: Double] = [:]
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
            guard let w = Range(m.range(at: 1), in: t), let v = Range(m.range(at: 2), in: t),
                  let key = girth(String(t[w])), let cm = number(String(t[v])), cm > 0, cm < 400 else { continue }
            out[key] = cm
        }
        return out.isEmpty ? nil : out
    }

    nonisolated private static func girth(_ word: String) -> String? {
        if word.hasPrefix("тали") { return "waist_cm" }
        if word.hasPrefix("груд") { return "chest_cm" }
        if word == "бедро" { return "thigh_cm" }
        if word.hasPrefix("бедр") { return "hips_cm" }
        if word == "шея" || word == "шеи" { return "neck_cm" }
        if word.hasPrefix("рук") || word.hasPrefix("бицепс") { return "arm_cm" }
        return nil
    }

    /// The groups of the first match, or nil.
    nonisolated private static func groups(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
        }
    }

    nonisolated private static func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }
}

extension Words {
    /// What the sheet says when the phrase gave nothing for the kind.
    static func parseFailure(_ kind: Kind, text: String) -> (title: String, hint: String) {
        let title = "Не понял, что записать"
        let hint: String = switch kind {
        case .set: "Похоже на подходы, но нет упражнения и веса. Допиши «присед 80 на 8» или выбери тип выше."
        case .water: "Похоже на воду, но нет количества. Допиши «стакан» или «300 мл» или выбери тип выше."
        case .measure: "Похоже на замер, но нет обхвата и числа. Допиши «талия 84» или выбери тип выше."
        case .food: "Не нашел еды. Допиши «творог 200 г» или выбери тип выше."
        case .spend: "Не нашел суммы. Допиши «такси 1600» или выбери тип выше."
        case .task: "Не нашел задачи. Допиши «позвонить в банк завтра в 10» или выбери тип выше."
        case .auto: "Не нашел ни еды, ни траты, ни задачи. Допиши подробнее или выбери тип выше."
        }
        return (title, hint)
    }
}
