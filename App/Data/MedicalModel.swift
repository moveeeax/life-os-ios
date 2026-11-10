import Foundation
import Observation

// MARK: Wire (life-os-cpp src/api/MedicalController.cpp, repositories/medical)

struct MedPerson: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let relation: String
    let note: String
}

/// A doctor or a clinic.
struct MedProvider: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    /// doctor or clinic.
    let kind: String
    let name: String
    let specialty: String
    let clinic: String
    let phone: String
    let email: String
    let address: String
    let note: String
}

/// A visit: when, why, what came of it, the follow-up day and its task.
struct MedVisit: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let personId: String
    let personName: String?
    let providerId: String?
    let providerName: String?
    let date: String
    let reason: String
    let outcome: String
    let followUp: String?
    let followUpTaskId: String?
}

/// A document: labs, a scan, a prescription; its files counted.
struct MedRecord: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let personId: String
    let personName: String?
    let visitId: String?
    let date: String
    /// lab, imaging, prescription, discharge, vaccination, certificate, other.
    let kind: String
    let title: String
    let note: String
    let files: Int
}

/// A medication as written by a doctor: the archive keeps it, never doses it.
struct MedMedication: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let personId: String
    let personName: String?
    let name: String
    let dose: String
    let schedule: String
    let startDate: String?
    let endDate: String?
    let endTaskId: String?
    let note: String
}

/// A private file of a record (FilesController): only ready ones are listed
/// for reading.
struct MedFile: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let contentType: String
    let bytes: Int
    /// pending or ready.
    let status: String
}

/// POST files: the row and where to PUT its bytes.
struct FileUpload: Decodable, Sendable {
    struct Target: Decodable, Sendable {
        let url: String
        let headers: [String: String]
    }
    let file: MedFile
    let upload: Target
}

/// GET files/{id}/download: a presigned link valid two minutes.
struct FileLink: Decodable, Sendable {
    let url: String
}

// MARK: Model

/// The family's medical archive: what is coming (follow-ups, medications
/// running out), the medications taken now, visits, documents with their
/// files, doctors and clinics.
///
/// Sources (life-os-cpp src/api/MedicalController.hpp): GET medical/people,
/// providers, visits, records, medications {current}. Writes go online at
/// once, not through the outbox: a new record's files need its id, and a
/// follow-up's task answers with the task. POST medical/visits, records,
/// medications, people; POST medical/visits/{id}/task and
/// medications/{id}/task. Files (src/api/FilesController.hpp): POST files,
/// PUT the bytes to the presigned URL, POST files/{id}/ready; GET files
/// {parent_kind, parent_id}; GET files/{id}/download.
@MainActor
@Observable
final class MedicalModel {
    struct Snapshot: Equatable {
        var people: [MedPerson] = []
        var providers: [MedProvider] = []
        var visits: [MedVisit] = []
        var records: [MedRecord] = []
        var medications: [MedMedication] = []

        var empty: Bool { visits.isEmpty && records.isEmpty && medications.isEmpty }

        /// Only one person's, or everyone's for nil.
        func of(_ person: String?) -> Snapshot {
            guard let person else { return self }
            return Snapshot(people: people, providers: providers,
                            visits: visits.filter { $0.personId == person },
                            records: records.filter { $0.personId == person },
                            medications: medications.filter { $0.personId == person })
        }
    }

    /// A date to keep in mind: a follow-up or a medication's last day.
    struct Soon: Identifiable, Equatable {
        enum Kind: Equatable { case visit, medication }
        let id: String
        let kind: Kind
        let date: String
        let title: String
        let person: String?
        let hasTask: Bool
    }

    nonisolated static let recordKinds = ["lab", "imaging", "prescription", "discharge", "vaccination",
                                          "certificate", "other"]

    private(set) var phase: Phase = .loading
    private(set) var day = Snapshot()
    /// A record's files, by record id, once opened.
    private(set) var files: [String: [MedFile]] = [:]
    private(set) var busy: Set<String> = []
    private(set) var problem: String?

    private let demo: Bool
    private let link = Link.shared
    private var ticket = UUID()

    init(demo: Bool) {
        self.demo = demo
        if demo {
            day = Self.demoSnapshot
            files = ["r1": [MedFile(id: "f1", name: "ОАК 28.10.pdf", contentType: "application/pdf", bytes: 182_000,
                                    status: "ready")]]
            phase = .shown
        }
    }

    var date: String { demo ? FoodModel.Snapshot.demoDate : Day.string() }

    /// The menu's line: the nearest date to keep in mind.
    var menuNote: String {
        if let s = Self.soon(day, today: date).first {
            return s.title + ", " + Words.dayLabel(s.date, today: date)
        }
        let n = day.medications.filter { Self.current($0, today: date) }.count
        return n > 0 ? Words.plural(n, "лекарство сейчас", "лекарства сейчас", "лекарств сейчас") : ""
    }

    func reload(fresh: Bool = false) async {
        guard !demo else { return }
        let ticket = UUID()
        self.ticket = ticket
        async let p: [MedPerson]? = fetch("medical/people", fresh: fresh)
        async let d: [MedProvider]? = fetch("medical/providers", fresh: fresh)
        async let v: [MedVisit]? = fetch("medical/visits", fresh: fresh)
        async let r: [MedRecord]? = fetch("medical/records", fresh: fresh)
        async let m: [MedMedication]? = fetch("medical/medications", ["tz": Day.zone], fresh: fresh)
        let (people, providers, visits, records, meds) = await (p, d, v, r, m)
        guard ticket == self.ticket else { return }
        if people == nil && visits == nil && phase == .loading && link.offline { return }
        day = Snapshot(people: people ?? day.people, providers: providers ?? day.providers,
                       visits: visits ?? day.visits, records: records ?? day.records,
                       medications: meds ?? day.medications)
        phase = .shown
    }

    /// A record's ready files.
    func open(_ r: MedRecord) async {
        guard !demo else { return }
        let list: [MedFile]? = await fetch("files", ["parent_kind": "medical_record", "parent_id": r.id], fresh: true)
        if let list { files[r.id] = list.filter { $0.status == "ready" } }
    }

    /// A file's bytes in a temporary file to show, under its own name.
    func download(_ f: MedFile) async -> URL? {
        guard !demo else { return nil }
        busy.insert(f.id)
        defer { busy.remove(f.id) }
        do {
            let link: FileLink = try await ask("GET", "files/\(f.id)/download", nil)
            guard let url = URL(string: link.url) else { return nil }
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LifeOS.Failure.transport(URLError(.badServerResponse)) }
            let dir = FileManager.default.temporaryDirectory.appending(path: f.id, directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let out = dir.appending(path: Self.safeName(f.name, type: f.contentType))
            try data.write(to: out)
            return out
        } catch {
            problem = SettingsModel.say(error)
            return nil
        }
    }

    /// A file added to a record: the row, the bytes to the store, ready.
    func attach(_ data: Data, name: String, type: String, to r: MedRecord) async {
        guard !demo else { return }
        busy.insert("upload-" + r.id)
        problem = nil
        defer { busy.remove("upload-" + r.id) }
        do {
            let made: FileUpload = try await ask("POST", "files", [
                "parent_kind": "medical_record", "parent_id": r.id, "name": name, "content_type": type,
                "bytes": data.count,
            ])
            guard let url = URL(string: made.upload.url) else { throw LifeOS.Failure.transport(URLError(.badServerResponse)) }
            var put = URLRequest(url: url)
            put.httpMethod = "PUT"
            for (k, v) in made.upload.headers { put.setValue(v, forHTTPHeaderField: k) }
            let (_, response) = try await URLSession.shared.upload(for: put, from: data)
            guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
                throw LifeOS.Failure.api(status: 502, code: "storage_refused", message: "Хранилище не приняло файл, попробуй еще раз.")
            }
            let _: MedFile = try await ask("POST", "files/\(made.file.id)/ready", [:])
            await open(r)
            await reload(fresh: true)
        } catch {
            problem = SettingsModel.say(error)
        }
    }

    /// A visit, record or medication taken out (`path` its own).
    func delete(_ path: String) async {
        guard !demo else { return }
        await run("delete") { _ = try await LifeOS.shared.call("DELETE", path) }
    }

    /// A task on a follow-up day or a medication's last day.
    func task(for s: Soon) async {
        guard !demo else { return }
        let path = s.kind == .visit ? "medical/visits/\(s.id)/task" : "medical/medications/\(s.id)/task"
        await run(s.id) {
            let _: Ignored = try await self.ask("POST", path, [:])
        }
    }

    /// A new visit, record, medication (and a person for it). True when the
    /// server took it.
    func create(_ path: String, _ json: [String: Any], newPerson: String?) async -> Bool {
        guard !demo else { return true }
        var ok = false
        await run("create") {
            var json = json
            if let newPerson {
                let p: MedPerson = try await self.ask("POST", "medical/people",
                                                      ["name": newPerson.trimmingCharacters(in: .whitespaces)])
                json["person_id"] = p.id
            }
            let _: Ignored = try await self.ask("POST", path, json)
            ok = true
        }
        return ok
    }

    private func run(_ what: String, _ work: () async throws -> Void) async {
        busy.insert(what)
        problem = nil
        defer { busy.remove(what) }
        do {
            try await work()
            await reload(fresh: true)
        } catch {
            problem = SettingsModel.say(error)
        }
    }

    private struct Ignored: Decodable {}

    private func ask<T: Decodable>(_ method: String, _ path: String, _ json: [String: Any]?) async throws -> T {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        let query = path.hasPrefix("medical/medications") ? ["tz": Day.zone] : [:]
        return try Wire.decode(T.self, from: try await LifeOS.shared.call(method, path, query: query, body: body))
    }

    private func fetch<T: Decodable & Sendable>(_ path: String, _ q: [String: String] = [:],
                                                fresh: Bool = false) async -> T? {
        try? await link.get(path, q, fresh: fresh)
    }

    // MARK: Building

    /// Taken now: started (or no start) and not ended before today.
    nonisolated static func current(_ m: MedMedication, today: String) -> Bool {
        (m.startDate ?? "") <= today && (m.endDate.map { $0 >= today } ?? true)
    }

    /// Follow-ups from today on and medications ending in the next 14 days,
    /// nearest first.
    nonisolated static func soon(_ s: Snapshot, today: String) -> [Soon] {
        let horizon = Day.string(14, from: Day.date(today) ?? .now)
        var out: [Soon] = s.visits.compactMap { v in
            guard let f = v.followUp, f >= today else { return nil }
            return Soon(id: v.id, kind: .visit, date: f, title: "Повторный прием: " + v.reason, person: v.personName,
                        hasTask: v.followUpTaskId != nil)
        }
        out += s.medications.compactMap { m in
            guard let e = m.endDate, e >= today, e <= horizon, current(m, today: today) else { return nil }
            return Soon(id: m.id, kind: .medication, date: e, title: "Заканчивается " + m.name, person: m.personName,
                        hasTask: m.endTaskId != nil)
        }
        return out.sorted { $0.date < $1.date }
    }

    // MARK: Words

    nonisolated static func kindTitle(_ kind: String) -> String {
        switch kind {
        case "lab": "Анализы"
        case "imaging": "Снимок"
        case "prescription": "Рецепт"
        case "discharge": "Выписка"
        case "vaccination": "Прививка"
        case "certificate": "Справка"
        default: "Другое"
        }
    }

    /// "1 таблетка · утром · до 20 нояб.".
    nonisolated static func medNote(_ m: MedMedication, today: String) -> String {
        var parts = [m.dose, m.schedule].filter { !$0.isEmpty }
        if let e = m.endDate { parts.append("до " + Words.dayLabel(e, today: today)) }
        return parts.joined(separator: " · ")
    }

    /// "182 КБ", "2,4 МБ".
    nonisolated static func size(_ bytes: Int) -> String {
        bytes < 1_048_576 ? "\(max(1, bytes / 1024)) КБ" : Num.dec(Double(bytes) / 1_048_576) + " МБ"
    }

    /// A name a file can carry on disk, with the extension its type has.
    nonisolated static func safeName(_ name: String, type: String) -> String {
        let ext = switch type {
        case "application/pdf": "pdf"
        case "image/png": "png"
        case "image/webp": "webp"
        case "image/heic": "heic"
        default: "jpg"
        }
        var base = name.replacingOccurrences(of: "/", with: "_").trimmingCharacters(in: .whitespaces)
        if base.isEmpty { base = "file" }
        return base.lowercased().hasSuffix("." + ext) ? base : base + "." + ext
    }
}

extension MedicalModel {
    /// An archive drawn for the design (-demo 1); people, doctors and
    /// documents are made up.
    nonisolated static let demoSnapshot = Snapshot(
        people: [.init(id: "p1", name: "Я", relation: "", note: ""),
                 .init(id: "p2", name: "Мама", relation: "мама", note: "")],
        providers: [
            .init(id: "v1", kind: "doctor", name: "Ермекова А. С.", specialty: "Терапевт", clinic: "Клиника Мейір",
                  phone: "+7 727 000 00 00", email: "", address: "", note: ""),
            .init(id: "v2", kind: "clinic", name: "Лаборатория Олимп", specialty: "", clinic: "", phone: "",
                  email: "", address: "Абая 10", note: ""),
        ],
        visits: [
            .init(id: "x1", personId: "p1", personName: "Я", providerId: "v1", providerName: "Ермекова А. С.",
                  date: "2026-10-28", reason: "Плановый осмотр", outcome: "Сдать анализы, прийти с результатами",
                  followUp: "2026-11-14", followUpTaskId: nil),
            .init(id: "x2", personId: "p2", personName: "Мама", providerId: nil, providerName: nil,
                  date: "2026-09-12", reason: "Прививка от гриппа", outcome: "", followUp: nil, followUpTaskId: nil),
        ],
        records: [
            .init(id: "r1", personId: "p1", personName: "Я", visitId: "x1", date: "2026-10-30", kind: "lab",
                  title: "Общий анализ крови", note: "", files: 1),
            .init(id: "r2", personId: "p2", personName: "Мама", visitId: "x2", date: "2026-09-12",
                  kind: "vaccination", title: "Сертификат прививки", note: "", files: 0),
        ],
        medications: [
            .init(id: "m1", personId: "p1", personName: "Я", name: "Витамин D", dose: "1 капсула",
                  schedule: "утром", startDate: "2026-10-28", endDate: "2026-11-20", endTaskId: nil, note: ""),
        ])
}
