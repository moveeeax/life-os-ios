import Testing
@testable import LifeOS

struct ReturnKeyTests {
    @Test func returnAtTheEndSends() {
        let r = ReturnKey.read("Твистер и Фри м и Coca-cola 0,4\n")
        #expect(r.send)
        #expect(r.text == "Твистер и Фри м и Coca-cola 0,4")
    }

    @Test func plainTextStays() {
        let r = ReturnKey.read("кофе 1200")
        #expect(!r.send)
        #expect(r.text == "кофе 1200")
    }

    @Test func pastedLineBreakBecomesASpace() {
        let r = ReturnKey.read("кофе\nсырник")
        #expect(!r.send)
        #expect(r.text == "кофе сырник")
    }

    @Test func emptyReturnSendsNothing() {
        let r = ReturnKey.read("\n")
        #expect(r.send)
        #expect(r.text.isEmpty)
    }
}
