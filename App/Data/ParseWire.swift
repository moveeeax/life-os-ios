import Foundation

// The parse jobs (life-os-cpp/docs/openapi.yaml): POST food/parse, money/parse
// and tasks/parse answer 202 {data: {id, status: queued}}; GET .../parse/{id}
// gives the job, `status` queued, running, done or failed, with its lines in
// `result` when done. Only the fields the sheet uses are decoded.

/// The answer to a POST of a parse: the job's id.
struct Queued: Decodable, Sendable {
    let id: String
}

/// A row the server made (a diary entry, a ledger row, a task, a tape
/// measurement): only its id, for "Отменить".
struct Created: Decodable, Sendable {
    let id: String
}

/// A job of the server's parse queue: its state.
protocol JobState: Decodable, Sendable {
    var id: String { get }
    var status: String { get }
    var error: String? { get }
    /// Present (true or false) on a server whose parses can apply their own
    /// rows (life-os-cpp feat/parse-unified-apply); nil before.
    var apply: Bool? { get }
}

extension JobState {
    var apply: Bool? { nil }
}

/// A parse job of one section: its state and its lines when done.
protocol ParseJob: JobState {
    associatedtype Line: Decodable & Sendable
    var result: [Line]? { get }
}

// MARK: GET food/parse/{id} (schemas FoodParseJob, FoodParseLine)

struct FoodParseLine: Decodable, Sendable, Equatable {
    let name: String
    let grams: Double
    let kcal: Double
    let proteinG: Double
    let fatG: Double
    let carbsG: Double
    /// One of the person's own products when the model matched one.
    let itemId: String?
    let estimated: Bool
}

struct FoodParseJob: ParseJob {
    let id: String
    let status: String
    let result: [FoodParseLine]?
    let error: String?
}

// MARK: GET money/parse/{id} (schemas MoneyParseJob, MoneyParseLine)

struct MoneyParseLine: Decodable, Sendable, Equatable {
    /// income or expense.
    let type: String
    let date: String
    /// HH:MM, when the text had it.
    let time: String?
    /// Null when the text named no account of the person.
    let accountId: String?
    let amount: Double
    let merchant: String
    let name: String
    let categoryId: String?
    /// What the receipt said, when its currency is not the account's.
    let receiptAmount: Double?
    let receiptCurrency: String?
    let fxNote: String?
    let note: String?
    let confidence: Double
}

struct MoneyParseJob: ParseJob {
    let id: String
    let status: String
    let result: [MoneyParseLine]?
    let error: String?
    let apply: Bool?
}

// MARK: GET tasks/parse/{id} (schemas TaskParseJob, TaskParseLine)

struct TaskParseLine: Decodable, Sendable, Equatable {
    let title: String
    /// finance, health, travel, growth, relationships or projects.
    let area: String
    /// 5min, 30min, deep, or null.
    let effort: String?
    /// YYYY-MM-DD, or null.
    let due: String?
    let nextStep: String?
}

struct TaskParseJob: ParseJob {
    let id: String
    let status: String
    let result: [TaskParseLine]?
    let error: String?
    let apply: Bool?
}

// MARK: GET parse/{id} (schema UnifiedParseJob)

/// One phrase to the rows of every kind it holds, in one job: each kind in
/// the format of its module's own parse, and filed as a finished job of that
/// module (`jobs`), whose accept route takes the rows.
struct UnifiedParseJob: JobState {
    struct Rows: Decodable, Sendable {
        struct Water: Decodable, Sendable { let ml: Int }
        struct Jobs: Decodable, Sendable {
            let food: String?
            let money: String?
            let tasks: String?
        }
        let food: [FoodParseLine]
        let money: [MoneyParseLine]
        let tasks: [TaskParseLine]
        let water: Water?
        let jobs: Jobs
    }
    let id: String
    let status: String
    let result: Rows?
    let error: String?
    let apply: Bool?
}
