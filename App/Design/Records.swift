import SwiftUI

// MARK: A money row

/// A spending or an income row: its amount, name, place, category, day and
/// account (of the same currency), changed (PATCH money/transactions/{id})
/// or deleted (DELETE). A pending row from a bank is confirmed elsewhere.
struct TransactionSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let tx: MoneyTransaction

    @State private var amount = ""
    @State private var name = ""
    @State private var merchant = ""
    @State private var category: String?
    @State private var account = ""
    @State private var date = Date.now
    @State private var sure = false

    private var setup: MoneySetup { shell.moneySetup }
    private var money: MoneyModel { shell.money }
    private var value: Double? { MoneySetup.amount(amount, tx.currency) }
    private var cats: [MoneyCategory] { money.categoryList.filter { $0.kind == tx.type && !$0.archived } }
    private var accounts: [MoneyAccount] {
        money.accounts.filter { $0.currency == tx.currency && (!$0.archived || $0.id == tx.accountId) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: tx.type == "income" ? "Доход" : "Трата") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormNumber(title: "Сумма", unit: tx.currency, text: $amount)
                    FormText(title: "Что", text: $name)
                    FormText(title: "Где", text: $merchant)
                    VStack(spacing: 0) {
                        menu("Категория", cats.first { $0.id == category }?.name ?? "без категории", first: true) {
                            Button("Без категории") { category = nil }
                            ForEach(cats) { c in Button(c.name) { category = c.id } }
                        }
                        menu("Счет", accounts.first { $0.id == account }?.name ?? "–") {
                            ForEach(accounts) { a in Button(a.name) { account = a.id } }
                        }
                    }
                    .padding(.horizontal, Space.l)
                    .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    FormDate(title: "День", date: $date)
                    FormSave(title: "Сохранить", ready: value != nil && !name.trimmingCharacters(in: .whitespaces).isEmpty,
                             busy: setup.busy, problem: setup.problem, action: save)
                    Button(sure ? "Точно удалить" : "Удалить", role: .destructive) {
                        guard sure else { sure = true; return }
                        Task {
                            if await setup.send("DELETE", "money/transactions/\(tx.id)") {
                                await money.reload()
                                dismiss()
                            }
                        }
                    }
                    .font(Typo.callout).foregroundStyle(Palette.alert).frame(minHeight: 44)
                }
                .padding(Space.edge)
            }
        }
        .onAppear {
            amount = Num.trim(abs(tx.amount))
            name = tx.name
            merchant = tx.merchant
            category = tx.categoryId
            account = tx.accountId
            if let d = Day.date(tx.date) { date = d }
        }
    }

    private func save() {
        guard let value else { return }
        let json: [String: Any] = [
            "amount": value, "name": name.trimmingCharacters(in: .whitespaces),
            "merchant": merchant.trimmingCharacters(in: .whitespaces),
            "category_id": category.map { $0 as Any } ?? NSNull(), "account_id": account,
            "date": Day.string(from: date),
        ]
        Task {
            if await setup.send("PATCH", "money/transactions/\(tx.id)", json) {
                await money.reload()
                dismiss()
            }
        }
    }

    private func menu<Items: View>(_ title: String, _ value: String, first: Bool = false,
                                   @ViewBuilder _ items: () -> Items) -> some View {
        Menu { items() } label: {
            HStack {
                Text(title).font(Typo.body).foregroundStyle(Palette.ink)
                Spacer()
                Text(value).font(Typo.body).foregroundStyle(Palette.ink2).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink3)
            }
            .frame(minHeight: 52)
            .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.hairline).frame(height: 1) } }
            .contentShape(Rectangle())
        }
    }
}

// MARK: A meal

/// A meal of the day: its entries, each with its grams and its meal to
/// change (PATCH food/entries/{id}) or to take out (DELETE); "Добавить" opens
/// the input sheet for food.
struct MealSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let meal: FoodModel.Meal

    @State private var open: String?
    @State private var grams = ""
    @State private var moveTo = 0

    private var model: FoodModel { shell.food }
    private var setup: FoodSetup { shell.foodSetup }
    private var entries: [FoodDay.Entry] { model.diary[meal.id] ?? [] }
    private var keys: [String] { FoodModel.order.map(\.key) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: meal.title) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if entries.isEmpty {
                        Text("В этом приеме пока ничего").font(Typo.meta).foregroundStyle(Palette.ink2)
                    } else {
                        Card {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                                entry(e, first: i == 0)
                            }
                        }
                    }
                    if let p = setup.problem { Text(p).font(Typo.meta).foregroundStyle(Palette.alert) }
                    InkButton(title: "Добавить") {
                        dismiss()
                        shell.open(.food, meal: meal.id)
                    }
                }
                .padding(Space.edge)
            }
        }
    }

    @ViewBuilder private func entry(_ e: FoodDay.Entry, first: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button {
                withAnimation(.snappy) {
                    open = open == e.id ? nil : e.id
                    grams = e.grams.map(Num.trim) ?? ""
                    moveTo = keys.firstIndex(of: e.meal) ?? 0
                }
            } label: {
                Row(title: e.name, subtitle: (e.grams.map { Num.trim($0) + " г · " } ?? "")
                        + "\(Num.int(Int(e.kcal.rounded()))) ккал · белок \(Int(e.proteinG.rounded())) г",
                    first: first) {
                    Image(systemName: open == e.id ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink3)
                }
            }
            .buttonStyle(.plain)
            if open == e.id {
                if e.grams != nil {
                    FormNumber(title: "Граммы", unit: "г", text: $grams)
                    Text("Калории и белок пересчитает сервер по продукту.").font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                Pills(items: FoodModel.order.map(\.title), selected: $moveTo)
                HStack {
                    Button("Сохранить") { save(e) }
                        .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink).frame(minHeight: 44)
                    Spacer()
                    Button("Удалить", role: .destructive) {
                        Task { if await setup.send("DELETE", "food/entries/\(e.id)") { await model.reload() } }
                    }
                    .font(Typo.callout).foregroundStyle(Palette.alert).frame(minHeight: 44)
                }
                .disabled(setup.busy)
            }
        }
        .padding(.bottom, open == e.id ? Space.s : 0)
    }

    private func save(_ e: FoodDay.Entry) {
        var json: [String: Any] = ["meal": keys[moveTo]]
        if e.grams != nil, let g = FoodSetup.number(grams), g > 0 { json["grams"] = g }
        Task {
            if await setup.send("PATCH", "food/entries/\(e.id)", json) {
                await model.reload()
                open = nil
            }
        }
    }
}

// MARK: Delete by holding

/// "Удалить" in the row's hold menu, asked once more before it goes.
struct DeleteMenu: ViewModifier {
    let title: String
    let enabled: Bool
    let delete: () async -> Void
    @State private var asking = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if enabled {
                    Button("Удалить", systemImage: "trash", role: .destructive) { asking = true }
                }
            }
            .confirmationDialog("Удалить «\(title)»?", isPresented: $asking, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { Task { await delete() } }
            } message: {
                Text("Это не отменить.")
            }
    }
}

extension View {
    func deleteMenu(_ title: String, enabled: Bool = true, _ delete: @escaping () async -> Void) -> some View {
        modifier(DeleteMenu(title: title, enabled: enabled, delete: delete))
    }
}
