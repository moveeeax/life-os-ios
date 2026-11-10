import Foundation
import Observation

// MARK: Wire (schemas TravelTrip, TravelCounter, TravelDocument)

/// A trip (schema TravelTrip); the plan, contacts, moments and warnings come
/// with GET of one trip only.
struct TripItem: Decodable, Sendable, Identifiable, Equatable {
    struct Cost: Decodable, Sendable, Equatable {
        let amount: Double
        let currency: String
    }
    struct Packing: Decodable, Sendable, Equatable {
        let done: Int
        let total: Int
    }
    struct Spends: Decodable, Sendable, Equatable {
        /// What was spent on the trip in each currency, never converted.
        let byCurrency: [Cost]
        let count: Int
    }
    struct PlanItem: Decodable, Sendable, Identifiable, Equatable {
        let id: String
        /// flight, stay, booking or note.
        let kind: String
        let date: String
        let time: String?
        let title: String
        let reference: String
        let note: String
        /// A stay: the check-out day.
        let endDate: String?
    }
    struct Contact: Decodable, Sendable, Identifiable, Equatable {
        let id: String
        let name: String
        let role: String
        let phone: String
        let email: String
    }
    struct Moment: Decodable, Sendable, Identifiable, Equatable {
        let id: String
        let date: String
        let text: String
        let place: String
    }
    struct Warning: Decodable, Sendable, Equatable {
        let holder: String
        let kind: String
        let validUntil: String
        /// passport_6_months or expires_during_trip.
        let reason: String
    }
    struct Allowed: Decodable, Sendable, Equatable {
        let rule: String
        let days: Int
    }

    let id: String
    let name: String
    let startDate: String
    let endDate: String
    let countries: [String]
    let note: String
    let bookedCost: Cost?
    let packing: Packing
    let spends: Spends
    var items: [PlanItem]?
    var contacts: [Contact]?
    var moments: [Moment]?
    var documentWarnings: [Warning]?
    var allowed: [Allowed]?
}

/// A rule counted today (schema TravelCounter): Schengen 90/180, residence.
struct TravelCounter: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let thresholdDays: Int
    /// at_most or over.
    let thresholdKind: String
    let used: Int
    let left: Int
    let reentry: String?
}

/// A passport, a visa, an insurance (schema TravelDocument).
struct TravelDocument: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let holder: String
    /// passport, visa, insurance or other.
    let kind: String
    let validUntil: String
}

// MARK: Model

/// The Travel section: the trip under way or the next one, the trips after
/// and before, the day counters and documents that run out soon; one trip
/// opened with its plan, packing, contacts and moments.
///
/// Sources (life-os-cpp/docs/openapi.yaml): GET travel/trips, GET
/// travel/trips/{id} {date}, GET travel/counters {date}, GET
/// travel/documents, GET tasks/items {trip} (the packing). Writes, through
/// the outbox: POST travel/trips/{id}/moments {date, text, place}, PATCH
/// tasks/items/{id} for packing.
@MainActor
@Observable
final class TravelModel {
    struct Snapshot: Equatable {
        /// Running today.
        var now: [TripItem] = []
        /// Not started, the nearest first.
        var coming: [TripItem] = []
        /// Ended, the latest first.
        var past: [TripItem] = []
        var counters: [TravelCounter] = []
        /// Documents that end within 180 days of `date`, the soonest first.
        var expiring: [TravelDocument] = []

        var empty: Bool { now.isEmpty && coming.isEmpty && past.isEmpty && counters.isEmpty }
    }

    private(set) var phase: Phase = .loading
    private(set) var day = Snapshot()
    /// Trips opened, by id, and their packing.
    private(set) var trips: [String: TripItem] = [:]
    private(set) var packing: [String: [TaskItem]] = [:]
    private(set) var busy = false
    private(set) var problem: String?

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            day = Self.snapshot(TravelModel.demoTrips, counters: TravelModel.demoCounters,
                                documents: TravelModel.demoDocuments, date: FoodModel.Snapshot.demoDate)
            for t in TravelModel.demoTrips { trips[t.id] = t }
            packing = TravelModel.demoPacking
            phase = .shown
        }
    }

    var date: String { demo ? FoodModel.Snapshot.demoDate : Day.string() }

    func reload(fresh: Bool = false) async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        let date = Day.string()
        async let t: [TripItem]? = fetch("travel/trips", ["limit": "50"], fresh: fresh)
        async let c: [TravelCounter]? = fetch("travel/counters", ["date": date], fresh: fresh)
        async let d: [TravelDocument]? = fetch("travel/documents", fresh: fresh)
        let (trips, counters, docs) = await (t, c, d)
        guard ticket == self.ticket else { return }
        if trips == nil && counters == nil && docs == nil && phase == .loading && link.offline { return }
        day = Self.snapshot(trips ?? [], counters: counters ?? [], documents: docs ?? [], date: date)
        phase = .shown
    }

    func open(_ trip: TripItem, fresh: Bool = false) async {
        guard !demo else { return }
        async let full: TripItem? = fetch("travel/trips/\(trip.id)", ["date": Day.string()], fresh: fresh)
        async let pack: [TaskItem]? = fetch("tasks/items", ["trip": trip.id, "limit": "200"])
        let (f, p) = await (full, pack)
        if var f {
            Self.apply(link.outbox.effects, trip: trip.id, to: &f)
            trips[trip.id] = f
        }
        if var p {
            for case let .taskStatus(id, done) in link.outbox.effects {
                for i in p.indices where p[i].id == id { p[i].status = done ? "done" : "open" }
            }
            packing[trip.id] = p
        }
    }

    func togglePacking(_ t: TaskItem, trip: String) {
        if let i = packing[trip]?.firstIndex(where: { $0.id == t.id }) {
            packing[trip]?[i].status = t.done ? "open" : "done"
        }
        guard !demo else { return }
        link.outbox.send(Write("PATCH", "tasks/items/\(t.id)", query: ["tz": Day.zone],
                               json: ["status": t.done ? "open" : "done"], effect: .taskStatus(id: t.id, done: !t.done)))
    }

    /// A moment of the trip today, shown at once.
    func addMoment(to trip: String, text: String, place: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var w = Write("POST", "travel/trips/\(trip)/moments",
                      json: ["date": date, "text": text, "place": place.trimmingCharacters(in: .whitespaces)])
        let effect = Effect.tripMoment(trip: trip, tempId: w.id.uuidString.lowercased(), date: date, text: text,
                                       place: place)
        w.effect = effect
        if var t = trips[trip] { Self.apply([effect], trip: trip, to: &t); trips[trip] = t }
        guard !demo else { return }
        link.outbox.send(w)
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:],
                                                fresh: Bool = false) async -> T? {
        try? await link.get(path, q, fresh: fresh)
    }
    /// Something new made online at once (POST `path`); true when the
    /// server took it. The lists are read again past the cache.
    func create(_ path: String, _ json: [String: Any], trip: TripItem? = nil) async -> Bool {
        guard !demo else { return true }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: json)
            _ = try await LifeOS.shared.call("POST", path, body: body)
            await reload(fresh: true)
            if let trip { await open(trip, fresh: true) }
            return true
        } catch {
            problem = SettingsModel.say(error)
            return false
        }
    }


    // MARK: Building

    nonisolated static func snapshot(_ trips: [TripItem], counters: [TravelCounter], documents: [TravelDocument],
                                     date: String) -> Snapshot {
        var s = Snapshot()
        s.now = trips.filter { $0.startDate <= date && $0.endDate >= date }
        s.coming = trips.filter { $0.startDate > date }.sorted { $0.startDate < $1.startDate }
        s.past = trips.filter { $0.endDate < date }.sorted { $0.endDate > $1.endDate }
        s.counters = counters
        let limit = Day.string(180, from: Day.date(date) ?? .now)
        s.expiring = documents.filter { $0.validUntil <= limit }.sorted { $0.validUntil < $1.validUntil }
        return s
    }

    nonisolated static func apply(_ effects: [Effect], trip: String, to t: inout TripItem) {
        for case let .tripMoment(id, temp, date, text, place) in effects where id == trip {
            var m = t.moments ?? []
            guard !m.contains(where: { $0.id == temp }) else { continue }
            m.append(.init(id: temp, date: date, text: text, place: place))
            t.moments = m
        }
    }

    // MARK: Words

    /// "через 18 дней", "идет: 3-й день из 7", "закончилась 2 нояб.".
    nonisolated static func when(_ t: TripItem, date: String) -> String {
        guard let today = Day.date(date), let start = Day.date(t.startDate), let end = Day.date(t.endDate) else {
            return ""
        }
        let cal = Day.calendar
        let to = cal.dateComponents([.day], from: today, to: start).day ?? 0
        if to > 0 { return to == 1 ? "завтра" : "через " + Words.plural(to, "день", "дня", "дней") }
        if today <= end {
            let n = (cal.dateComponents([.day], from: start, to: today).day ?? 0) + 1
            let all = (cal.dateComponents([.day], from: start, to: end).day ?? 0) + 1
            return "идет: \(n)-й день из \(all)"
        }
        return "закончилась " + Words.dayLabel(t.endDate, today: date)
    }

    /// "12–19 дек.", "28 нояб. – 3 дек.".
    nonisolated static func dates(_ t: TripItem) -> String {
        guard let a = Day.date(t.startDate), let b = Day.date(t.endDate) else { return "" }
        let f = DateFormatter()
        f.calendar = Day.calendar
        f.locale = Locale(identifier: "ru_RU")
        let cal = Day.calendar
        if cal.component(.month, from: a) == cal.component(.month, from: b) {
            f.dateFormat = "d"
            let first = f.string(from: a)
            f.dateFormat = "d MMM"
            return first + "–" + f.string(from: b)
        }
        f.dateFormat = "d MMM"
        return f.string(from: a) + " – " + f.string(from: b)
    }

    /// What was spent and booked, each in its own currency.
    nonisolated static func money(_ t: TripItem) -> String? {
        var parts: [String] = []
        if let b = t.bookedCost { parts.append("брони \(Num.int(Int(b.amount.rounded()))) \(Words.currency(b.currency))") }
        let spent = t.spends.byCurrency.filter { $0.amount > 0 }
            .map { "\(Num.int(Int($0.amount.rounded()))) \(Words.currency($0.currency))" }
        if !spent.isEmpty { parts.append("потрачено " + spent.joined(separator: " и ")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    nonisolated static func documentKind(_ k: String) -> String {
        switch k {
        case "passport": "Паспорт"
        case "visa": "Виза"
        case "insurance": "Страховка"
        default: "Документ"
        }
    }

    nonisolated static func warning(_ w: TripItem.Warning) -> String {
        let what = documentKind(w.kind) + (w.holder.isEmpty ? "" : ", " + w.holder)
        return w.reason == "passport_6_months"
            ? "\(what): меньше 6 месяцев после поездки"
            : "\(what): кончается во время поездки"
    }
}

extension TravelModel {
    nonisolated static let demoTrips: [TripItem] = [
        TripItem(id: "t1", name: "Тбилиси", startDate: "2026-11-27", endDate: "2026-12-03", countries: ["GE"],
                 note: "", bookedCost: .init(amount: 412, currency: "USD"), packing: .init(done: 3, total: 9),
                 spends: .init(byCurrency: [], count: 0),
                 items: [
                    .init(id: "i1", kind: "flight", date: "2026-11-27", time: "06:40", title: "Алматы → Тбилиси",
                          reference: "KC 0157", note: "", endDate: nil),
                    .init(id: "i2", kind: "stay", date: "2026-11-27", time: nil, title: "Апартаменты в Сололаки",
                          reference: "", note: "", endDate: "2026-12-03"),
                    .init(id: "i3", kind: "flight", date: "2026-12-03", time: "22:15", title: "Тбилиси → Алматы",
                          reference: "KC 0158", note: "", endDate: nil),
                 ],
                 contacts: [.init(id: "k1", name: "Нино", role: "хозяйка жилья", phone: "+995 555 01 02 03", email: "")],
                 moments: [], documentWarnings: [], allowed: []),
        TripItem(id: "t2", name: "Стамбул", startDate: "2026-09-12", endDate: "2026-09-19", countries: ["TR"],
                 note: "", bookedCost: .init(amount: 980, currency: "USD"), packing: .init(done: 12, total: 12),
                 spends: .init(byCurrency: [.init(amount: 21400, currency: "TRY"), .init(amount: 145, currency: "USD")],
                               count: 31),
                 items: [], contacts: [],
                 moments: [.init(id: "mo1", date: "2026-09-14", text: "Паром на азиатский берег на закате", place: "Кадыкёй")],
                 documentWarnings: [], allowed: []),
    ]

    nonisolated static let demoCounters: [TravelCounter] = [
        .init(id: "r1", name: "Шенген 90/180", thresholdDays: 90, thresholdKind: "at_most", used: 14, left: 76, reentry: nil),
        .init(id: "r2", name: "Резидентство KZ", thresholdDays: 183, thresholdKind: "over", used: 241, left: -57, reentry: nil),
    ]

    nonisolated static let demoDocuments: [TravelDocument] = [
        .init(id: "doc1", holder: "", kind: "insurance", validUntil: "2026-12-01"),
    ]

    nonisolated static let demoPacking: [String: [TaskItem]] = [
        "t1": [
            TaskItem(id: "p1", title: "Паспорт", area: "travel", due: nil, nextStep: "", note: "", status: "done",
                     projectTitle: nil, goalTitle: nil),
            TaskItem(id: "p2", title: "Страховка до 4 дек.", area: "travel", due: "2026-11-25", nextStep: "", note: "",
                     status: "open", projectTitle: nil, goalTitle: nil),
            TaskItem(id: "p3", title: "Зарядка и переходник", area: "travel", due: nil, nextStep: "", note: "",
                     status: "open", projectTitle: nil, goalTitle: nil),
        ],
    ]
}
