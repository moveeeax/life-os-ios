import Foundation
import Observation

/// Talking with Ani's agent, as the site's chat panel does (life-os-cpp,
/// frontend/src/pages/now/ani/chat.ts): a message queues a turn, the worker
/// wakes her agent (about 30 s when it sleeps), and the turn is read until it
/// ends: every second for ten seconds, then every five. Her reply is spoken in
/// her voice (GET /ani/turns/{id}/speech). A change her agent proposes is made
/// only on Confirm, and read until the worker has made it.
@MainActor
@Observable
final class Chat {
    enum State: Equatable {
        /// Checking the session at start.
        case starting
        /// No session and no saved login: the app's SignIn takes over.
        case signedOut
        case idle
        /// The turn is queued or running.
        case waiting
    }

    private(set) var state: State = .starting
    /// The last turn: what she said, and the changes she proposes.
    private(set) var turn: Turn?
    /// Why the last message or confirm did not go through.
    private(set) var problem: String?

    /// Called with an action's kind once the worker has made it (the
    /// screens it changes load again: a meal, expenses).
    @ObservationIgnored var onMade: (String) -> Void = { _ in }

    let voice = Voice()
    /// Her screen is up: a reply that ends while it is down is kept for
    /// the next opening but not spoken.
    var inFront = false
    private let api = LifeOS.shared

    /// The session is the app's (SignIn): only checked here, never asked
    /// for. A network that is down leaves her idle; sending says why.
    func start() async {
        // Reopened while a turn runs: it is still being read.
        guard state != .waiting else { return }
        state = await session()
    }

    private func session() async -> State {
        do {
            try await api.check()
            return .idle
        } catch LifeOS.Failure.signedOut {
            return .signedOut
        } catch {
            return .idle
        }
    }

    func send(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, state == .idle else { return }
        problem = nil
        state = .waiting
        do {
            let queued: Turn = try await api.data("POST", "ani/messages",
                                                  json: ["text": text, "tz": TimeZone.current.identifier])
            turn = queued
            let done = try await follow(queued.id)
            turn = done
            state = .idle
            if done.status == "failed" {
                problem = Self.failure(done.error)
            } else if done.reply != nil {
                await speak(done.id)
            }
        } catch {
            state = await session()
            problem = Self.refusal(error)
        }
    }

    func confirm(_ action: Action) async {
        await answer(action, "confirm")
    }

    func cancel(_ action: Action) async {
        await answer(action, "cancel")
    }

    // MARK: Turns

    /// Reads a turn until it ends.
    private func follow(_ id: String) async throws -> Turn {
        let started = Date()
        while true {
            let wait = Date().timeIntervalSince(started) < 10 ? 1.0 : 5.0
            try await Task.sleep(for: .seconds(wait))
            let t: Turn = try await api.data("GET", "ani/turns/\(id)")
            turn = t
            if !t.open { return t }
        }
    }

    private func speak(_ id: String) async {
        guard inFront, let (mp3, _) = try? await api.bytes("GET", "ani/turns/\(id)/speech"), inFront
        else { return }
        await voice.say(mp3)
    }

    private func answer(_ action: Action, _ verb: String) async {
        guard let turnID = turn?.id else { return }
        problem = nil
        do {
            let _: Action = try await api.data("POST", "ani/actions/\(action.id)/\(verb)", json: [:])
            // Read the turn until the worker has made the change (2 s, 15 times).
            for _ in 0..<15 {
                let t: Turn = try await api.data("GET", "ani/turns/\(turnID)")
                turn = t
                let now = t.actions.first { $0.id == action.id }
                if let now, now.status != "confirmed" && now.status != "running" {
                    if now.status == "done" { onMade(now.kind) }
                    break
                }
                try await Task.sleep(for: .seconds(2))
            }
        } catch {
            problem = "Не получилось. Попробуй еще раз."
        }
    }

    // MARK: Words

    /// Why a turn failed (chat.ts failure).
    private static func failure(_ code: String?) -> String {
        switch code {
        case "busy": "Все места для агентов заняты. Попробуй через пару минут."
        case "budget": "Лимит агента на этот месяц исчерпан."
        case "timeout": "Агент не успел проснуться. Попробуй еще раз."
        case "unavailable": "Агент не ответил. Попробуй еще раз."
        default: "Что-то пошло не так. Попробуй еще раз."
        }
    }

    /// Why a message was not taken (chat.ts refusal).
    private static func refusal(_ error: Error) -> String {
        guard case let LifeOS.Failure.api(status, code, _) = error else {
            if case LifeOS.Failure.signedOut = error { return "Сессия закончилась, войди снова." }
            return "Сообщение не отправилось. Попробуй еще раз."
        }
        switch code {
        case "turn_open": return "Она еще отвечает на прошлое сообщение."
        case "busy", "budget": return failure(code)
        case "invalid_text": return "Сообщение не длиннее 4000 символов."
        default:
            if status == 404 { return "Агент Ани выключен в настройках сайта." }
            if status == 429 { return "Слишком много сообщений за час. Попробуй позже." }
            return "Сообщение не отправилось. Попробуй еще раз."
        }
    }
}
