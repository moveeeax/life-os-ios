import Foundation

// The money section's answers (life-os-cpp/docs/openapi.yaml, tag money).
// Amounts are in their own currency; nothing here is summed across currencies.

// MARK: GET money/reports/period (schema MoneyReport)

struct MoneyReport: Decodable, Sendable {
    /// Schema MoneyCurrencyBlock: one currency's period.
    struct Block: Decodable, Sendable {
        /// Schema MoneyCategoryTotal.
        struct Line: Decodable, Sendable {
            let categoryId: String
            let spent: Double
            /// Only when the category's budget is in this block's currency.
            let budget: Double?
        }

        let currency: String
        let income: Double
        /// Expenses plus signed adjustments.
        let expense: Double
        /// Median of the three periods before.
        let median3Expense: Double?
        let categories: [Line]
    }

    let blocks: [Block]
}

// MARK: GET money/categories (schema MoneyCategory)

struct MoneyCategory: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    /// expense or income.
    let kind: String
    /// With budgetCurrency, or neither.
    let budgetMax: Double?
    let budgetCurrency: String?
    let archived: Bool
}

// MARK: GET money/accounts (schema MoneyAccount)

struct MoneyAccount: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let bank: String
    /// card, cash, deposit or other.
    let kind: String
    let currency: String
    /// Computed by the server from posted rows only.
    let balance: Double
    let archived: Bool
}

// MARK: GET money/currencies, GET money/rates (schemas MoneyCurrency, MoneyRate)

struct MoneyCurrencyInfo: Decodable, Sendable {
    let code: String
    /// Decimals of the smallest unit: 2 for KZT, 8 for BTC.
    let decimals: Int
}

struct MoneyRate: Decodable, Sendable {
    let quote: String
    /// Units of the quote per 1 USD.
    let perUsd: Double
}

// MARK: GET money/reports/balances (schema MoneyBalanceGroup)

/// One currency's accounts and their total; the answer is `data: [MoneyBalances]`.
struct MoneyBalances: Decodable, Sendable {
    let currency: String
    let total: Double
    let accounts: [MoneyAccount]
}

// MARK: GET money/transactions (schema MoneyTransaction)

/// A row of the ledger. The list comes as `{data, total, limit, offset}`;
/// `Link.get` takes `data`.
struct MoneyTransaction: Decodable, Sendable, Identifiable {
    let id: String
    /// income, expense or fx_adjustment.
    let type: String
    /// YYYY-MM-DD.
    let date: String
    /// HH:MM, when known.
    let time: String?
    let accountId: String
    /// The account's currency.
    let currency: String
    /// Positive, except an adjustment, which carries its sign.
    let amount: Double
    let categoryId: String?
    let merchant: String
    let name: String
    /// posted or pending.
    let status: String
}
