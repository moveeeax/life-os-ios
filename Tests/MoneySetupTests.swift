import Foundation
import Testing
@testable import LifeOS

@MainActor struct MoneySetupTests {
    @Test func rateTheBiggerSideUp() {
        let a = TransferSheet.rate(100, "USD", 51_240, "KZT")
        #expect(a.hasPrefix("1 $ = 512"))
        #expect(a.hasSuffix(" ₸"))
        let b = TransferSheet.rate(51_240, "KZT", 100, "USD")
        #expect(b.hasPrefix("1 $ = 512"))
        #expect(TransferSheet.rate(0, "USD", 1, "KZT") == "")
    }

    @Test func amountsAndWords() {
        #expect(MoneySetup.amount("1 500,555", "USD") == 1500.56)
        #expect(MoneySetup.amount("", "USD") == nil)
        #expect(MoneySetup.kindTitle("deposit") == "Вклад")
        let refused = LifeOS.Failure.api(status: 409, code: "invariant",
                                         message: "different currencies: the amount received is needed")
        #expect(MoneySetup.say(refused) == "Валюты разные: нужна сумма, которая пришла.")
    }
}
