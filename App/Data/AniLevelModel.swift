import Foundation
import Observation

/// GET ani/level (life-os-cpp schema AniLevel): Ani's level and the four
/// scales it comes from. Her level is the lowest of the scales'.
struct AniLevelWire: Decodable, Sendable, Equatable {
    struct Scale: Decodable, Sendable, Equatable, Identifiable {
        /// tasks, body, food or money.
        let id: String
        let level: Int
        let points: Int
        /// Points that reached this level, and those that reach the next.
        let from: Int
        let to: Int
        /// Points of the last 7 counted days.
        let week: Int
        /// A debt of attention holds: the scale earns half until it is gone.
        let debt: Bool
    }

    let level: Int
    let weakest: String
    let scales: [Scale]
}

/// Ani's level as her screen shows it. Nil until the server has answered, and
/// for good on a server without the route (404): her screen then keeps the
/// state line it had.
@MainActor @Observable
final class AniLevelModel {
    private(set) var wire: AniLevelWire?
    private let demo: Bool
    private let link = Link.shared

    init(demo: Bool) {
        self.demo = demo
        if demo { wire = Self.demoLevel }
    }

    func reload() async {
        guard !demo else { return }
        do {
            wire = try await link.get("ani/level", ["tz": Day.zone], fresh: true)
        } catch LifeOS.Failure.api(404, _, _) {
            wire = nil
        } catch {
            // Kept as it was: no network shows the last level.
        }
    }

    /// The four scales, the lowest first as the sheet lists them; equal ones
    /// stay in the order tasks, body, food, money.
    var ordered: [AniLevelWire.Scale] {
        guard let wire else { return [] }
        let order = ["tasks", "body", "food", "money"]
        return wire.scales.sorted {
            $0.points != $1.points ? $0.points < $1.points
                : (order.firstIndex(of: $0.id) ?? 9) < (order.firstIndex(of: $1.id) ?? 9)
        }
    }

    nonisolated static func title(_ id: String) -> String {
        switch id {
        case "tasks": "Дела"
        case "body": "Тело"
        case "food": "Еда"
        case "money": "Деньги"
        default: id
        }
    }

    /// How far a scale is from its next level, 0...1.
    nonisolated static func progress(_ s: AniLevelWire.Scale) -> Double {
        guard s.to > s.from else { return 0 }
        return min(1, max(0, Double(s.points - s.from) / Double(s.to - s.from)))
    }

    /// "ещё 85 очков": what the scale lacks for its next level.
    nonisolated static func lacks(_ s: AniLevelWire.Scale) -> String {
        let n = max(0, s.to - s.points)
        let mod100 = n % 100, mod10 = n % 10
        let word = (11...14).contains(mod100) ? "очков" : mod10 == 1 ? "очко" : (2...4).contains(mod10) ? "очка" : "очков"
        return "ещё \(n) \(word)"
    }

    /// The design's example (-demo 1): the weakest scale holds the level.
    nonisolated static let demoLevel = AniLevelWire(level: 6, weakest: "body", scales: [
        .init(id: "tasks", level: 9, points: 2_950, from: 2_600, to: 3_150, week: 140, debt: false),
        .init(id: "body", level: 6, points: 1_310, from: 1_250, to: 1_650, week: 40, debt: false),
        .init(id: "food", level: 8, points: 2_380, from: 2_100, to: 2_600, week: 95, debt: false),
        .init(id: "money", level: 7, points: 1_820, from: 1_650, to: 2_100, week: 120, debt: false),
    ])
}
