import Foundation
import Testing
@testable import LifeOS

struct AniTalkTests {
    @Test func cardGoesOnlyWhenEveryProposalIsThrough() {
        #expect(AniTalk.settled(["done", "cancelled"]))
        #expect(!AniTalk.settled(["done", "pending"]))
        #expect(!AniTalk.settled(["done", "running"]))
        #expect(!AniTalk.settled(["done", "failed"]))
        #expect(!AniTalk.settled([]))
    }

    @Test func lineTakesReplyThenCueThenGreeting() {
        #expect(AniTalk.line(reply: "Записала.", cue: "Обед еще не записан. Запишем?") == "Записала.")
        #expect(AniTalk.line(reply: nil, cue: "Обед еще не записан. Запишем?") == "Обед еще не записан. Запишем?")
        #expect(AniTalk.line(reply: "", cue: nil) == "Привет. Что записать?")
        #expect(AniTalk.line(reply: nil, cue: "") == "Привет. Что записать?")
    }

    @Test func problemSaysTheSessionIsGone() {
        #expect(AniTalk.problem(signedOut: true, nil) == "Сессия закончилась, войди снова.")
        #expect(AniTalk.problem(signedOut: true, "Лимит агента на этот месяц исчерпан.")
            == "Лимит агента на этот месяц исчерпан.")
        #expect(AniTalk.problem(signedOut: false, nil) == nil)
    }

    @Test func proposalWords() {
        #expect(AniTalk.word("done") == "готово")
        #expect(AniTalk.word("running") == "делаю…")
        #expect(AniTalk.word("expired") == "истекло")
        #expect(AniTalk.kindWord("create_task") == "задача")
        #expect(AniTalk.kindWord("tg_send") == "Telegram")
        #expect(AniTalk.kindWord("something_new") == nil)
    }

    @Test func theArrowWaitsForHerAnswer() {
        #expect(AniTalk.canSend(.idle))
        #expect(!AniTalk.canSend(.waiting))
        #expect(!AniTalk.canSend(.starting))
        #expect(!AniTalk.canSend(.signedOut))
    }

    @Test func dictationDoesNotRefillAfterSend() {
        #expect(AniTalk.fill(heard: "запиши кофе", sent: false) == "запиши кофе")
        #expect(AniTalk.fill(heard: "запиши кофе 300 ккал", sent: true) == nil)
        #expect(AniTalk.fill(heard: "", sent: false) == nil)
    }
}
