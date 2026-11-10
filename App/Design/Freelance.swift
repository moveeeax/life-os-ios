import SwiftUI

/// The practice's two sheets: an income or expense (for a deal, when opened
/// from one) and a new deal.
enum FreelanceSheet: Identifiable {
    case entry(deal: FreelanceDeal?)
    case deal

    var id: String {
        switch self {
        case let .entry(deal): "entry-" + (deal?.id ?? "")
        case .deal: "deal"
        }
    }
}

/// The practice over the tab: the month per currency, the open deals, the
/// clients, the latest entries, the year by month, the closed deals.
struct FreelanceScreen: View {
    @Environment(Shell.self) private var shell
    @State private var open: FreelanceDeal?

    private var model: FreelanceModel { shell.freelance }
    private var d: FreelanceModel.Snapshot { model.day }

    var body: some View {
        Page(title: "Freelance", back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                Placeholder(height: 90); Placeholder(height: 120); Placeholder(height: 80)
            default:
                content
            }
        }
        .task { await model.reload() }
        .sheet(item: $open) { deal in
            DealCard(deal: model.day.deals.first { $0.id == deal.id } ?? deal)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    @ViewBuilder private var content: some View {
        if d.empty {
            EmptyBlock(text: "Клиентов и сделок пока нет. Заведи первую сделку, к ней потом пишутся оплаты и шаги.",
                       action: "Новая сделка") { shell.freelanceSheet = .deal }
        } else {
            month
            deals
            clients
            entries
            year
            closed
        }
    }

    /// This month, one figure per currency: income, with the expenses under it.
    @ViewBuilder private var month: some View {
        let totals = d.totals(model.month)
        let name = FreelanceModel.monthTitle(model.month)
        if totals.isEmpty {
            Text("В \(name.lowercased()) записей нет").font(Typo.meta).foregroundStyle(Palette.ink2)
        } else {
            Ledger {
                ForEach(totals, id: \.currency) { t in
                    Figure(value: (t.net < 0 ? "\u{2212}" : "")
                        + Num.amount(abs(t.net), decimals: MoneyModel.defaultDecimals(t.currency))
                        .replacingOccurrences(of: "\u{202F}", with: " "),
                           unit: Words.currency(t.currency),
                           caption: name + ", чистыми" + (t.expense > 0 || t.income > 0 ? "\n" + FreelanceModel.totalNote(t) : ""))
                }
            }
        }
    }

    @ViewBuilder private var deals: some View {
        BlockTitle(title: "Сделки", trailing: "Новая", action: { shell.freelanceSheet = .deal })
        if d.openDeals.isEmpty {
            Text("Открытых сделок нет").font(Typo.meta).foregroundStyle(Palette.ink2)
        }
        ForEach(d.openDeals) { deal in
            Button { open = deal } label: { DealTile(deal: deal) }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private var clients: some View {
        if !d.clients.isEmpty {
            BlockTitle(title: "Клиенты")
            Card {
                ForEach(Array(d.clients.enumerated()), id: \.element.id) { i, c in
                    Row(title: c.name, subtitle: FreelanceScreen.clientNote(c), first: i == 0) { EmptyView() }
                }
            }
        }
    }

    @ViewBuilder private var entries: some View {
        if !d.entries.isEmpty {
            BlockTitle(title: "Записи")
            Card {
                ForEach(Array(d.entries.prefix(10).enumerated()), id: \.element.id) { i, e in
                    EntryRow(entry: e, today: model.date, first: i == 0)
                        .deleteMenu(FreelanceModel.entryTitle(e), enabled: !e.waiting) { await model.delete(entry: e) }
                }
            }
        }
    }

    /// The months of the year that have entries, each currency apart.
    @ViewBuilder private var year: some View {
        let months = d.months.filter { $0.entries > 0 }
        if months.count > 1 {
            BlockTitle(title: "По месяцам", trailing: String(model.date.prefix(4)))
            Card {
                ForEach(Array(months.enumerated()), id: \.element.month) { i, m in
                    Row(title: FreelanceModel.monthTitle(m.month),
                        subtitle: m.totals.map { FreelanceModel.net($0.net, $0.currency) }.joined(separator: " · "),
                        first: i == 0) { EmptyView() }
                }
            }
        }
    }

    @ViewBuilder private var closed: some View {
        if !d.closedDeals.isEmpty {
            BlockTitle(title: "Закрытые сделки")
            Card {
                ForEach(Array(d.closedDeals.prefix(8).enumerated()), id: \.element.id) { i, deal in
                    Button { open = deal } label: {
                        Row(title: deal.title,
                            subtitle: [FreelanceModel.stageTitle(deal.stage), FreelanceModel.dealNote(deal)]
                                .filter { !$0.isEmpty }.joined(separator: " · "),
                            first: i == 0) {
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.ink3)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// "1 открытая сделка · всего 6 400 €".
    nonisolated static func clientNote(_ c: FreelanceClient) -> String {
        var parts: [String] = []
        if c.openDeals > 0 { parts.append(Words.plural(c.openDeals, "открытая сделка", "открытые сделки", "открытых сделок")) }
        let got = FreelanceModel.amounts(c.income)
        if !got.isEmpty { parts.append("всего " + got) }
        if parts.isEmpty && !c.contact.isEmpty { parts.append(c.contact) }
        return parts.joined(separator: " · ")
    }
}

/// An open deal in the list: title, stage, client, value and what came in.
struct DealTile: View {
    let deal: FreelanceDeal

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(deal.title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Space.s)
                Text(FreelanceModel.stageTitle(deal.stage)).font(Typo.meta)
                    .foregroundStyle(deal.stage == "active" ? Palette.ink : Palette.ink2)
            }
            let note = FreelanceModel.dealNote(deal)
            if !note.isEmpty {
                Text(note).font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            if let v = deal.value, let cur = deal.currency, v > 0,
               let got = deal.received.first(where: { $0.currency == cur }) {
                Progress(value: min(got.amount / v, 1), tint: Palette.ink)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// One income or expense: what it was, when and for whom, the signed amount.
struct EntryRow: View {
    let entry: FreelanceEntry
    var today = Day.string()
    var first = false

    var body: some View {
        Row(title: FreelanceModel.entryTitle(entry), subtitle: subtitle, first: first) {
            Text(FreelanceModel.signed(entry)).font(Typo.small)
                .foregroundStyle(entry.kind == "income" ? Palette.ink : Palette.ink2)
                .lineLimit(1)
        }
        .opacity(entry.waiting ? 0.6 : 1)
    }

    private var subtitle: String {
        var parts = [Words.dayLabel(entry.date, today: today)]
        if !entry.note.isEmpty, let c = entry.clientName { parts.append(c) }
        if let t = entry.dealTitle { parts.append(t) }
        if entry.waiting { parts.append("отправляется") }
        return parts.joined(separator: " · ")
    }
}

/// A deal open: its stage to move, value and income, next steps, entries.
struct DealCard: View {
    @Environment(Shell.self) private var shell
    let deal: FreelanceDeal
    @State private var stage = 0
    @State private var step = ""
    @State private var entry = false
    @FocusState private var typing: Bool

    private var model: FreelanceModel { shell.freelance }
    private var stages: [String] { FreelanceModel.stages }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(deal.title).font(Typo.title).foregroundStyle(Palette.ink)
                    let note = FreelanceModel.dealNote(deal)
                    if !note.isEmpty { Text(note).font(Typo.meta).foregroundStyle(Palette.ink2) }
                    if let dates = dates { Text(dates).font(Typo.meta).foregroundStyle(Palette.ink2) }
                }

                Pills(items: stages.map(FreelanceModel.stageTitle), selected: $stage)
                    .onChange(of: stage) { _, i in
                        withAnimation(.snappy) { model.setStage(deal, stages[i]) }
                    }

                if !deal.note.isEmpty {
                    Text(deal.note).font(Typo.callout).foregroundStyle(Palette.ink2)
                }

                steps

                let mine = model.day.entries.filter { $0.dealId == deal.id }
                if !mine.isEmpty {
                    BlockTitle(title: "Оплаты и расходы")
                    Card {
                        ForEach(Array(mine.enumerated()), id: \.element.id) { i, e in
                            EntryRow(entry: e, today: model.date, first: i == 0)
                                .deleteMenu(FreelanceModel.entryTitle(e), enabled: !e.waiting) { await model.delete(entry: e) }
                        }
                    }
                }

                InkButton(title: "Записать оплату") { entry = true }
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
        .task {
            stage = stages.firstIndex(of: deal.stage) ?? 0
            await model.open(deal)
        }
        .sheet(isPresented: $entry) {
            FreelanceSheetView(sheet: .entry(deal: deal))
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    /// "15 сент. · до 20 дек.".
    private var dates: String? {
        var parts: [String] = []
        if let s = deal.startDate { parts.append(Words.dayLabel(s, today: model.date)) }
        if let e = deal.endDate { parts.append("до " + Words.dayLabel(e, today: model.date)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder private var steps: some View {
        let list = (model.steps[deal.id] ?? []).sorted { !$0.done && $1.done }
        BlockTitle(title: "Шаги", trailing: list.isEmpty ? nil : "\(list.filter(\.done).count) из \(list.count)")
        if !list.isEmpty {
            Card {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                    TaskRow(task: t, today: model.date, first: i == 0,
                            toggle: { withAnimation(.snappy) { model.toggle(t, of: deal.id) } }, open: {})
                }
            }
        }
        HStack(spacing: Space.s) {
            TextField("Следующий шаг", text: $step)
                .focused($typing)
                .submitLabel(.done)
                .onSubmit(addStep)
                .font(Typo.body).foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.l).frame(height: 52)
                .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            if !step.trimmingCharacters(in: .whitespaces).isEmpty {
                PlusButton(action: addStep)
            }
        }
    }

    private func addStep() {
        withAnimation(.snappy) { model.addStep(step, to: deal.id) }
        step = ""
        typing = false
    }
}

/// The sheet behind the knob and "Новая": an entry or a new deal.
struct FreelanceSheetView: View {
    let sheet: FreelanceSheet

    var body: some View {
        switch sheet {
        case let .entry(deal): EntrySheet(deal: deal)
        case .deal: NewDealSheet()
        }
    }
}

/// The currencies to pick from: the practice's own first, then the
/// accounts', then dollars.
@MainActor private func freelanceCurrencies(_ shell: Shell, first: String? = nil) -> [String] {
    var list: [String] = []
    if let first { list.append(first) }
    list += shell.freelance.day.deals.compactMap(\.currency)
    list += shell.freelance.day.entries.map(\.currency)
    list += shell.money.accounts.map(\.currency)
    list += ["USD", "EUR", "KZT"]
    var seen = Set<String>()
    return list.filter { seen.insert($0).inserted }
}

/// An income or an expense of the practice.
struct EntrySheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let deal: FreelanceDeal?

    @State private var kind = 0
    @State private var amount = ""
    @State private var currency = 0
    @State private var client: String?
    @State private var dealId: String?
    @State private var date = Date.now
    @State private var note = ""
    @FocusState private var typing: Bool

    private var model: FreelanceModel { shell.freelance }
    private var currencies: [String] { freelanceCurrencies(shell, first: deal?.currency) }
    private var code: String { currencies[min(currency, currencies.count - 1)] }
    private var value: Double? { FreelanceModel.parse(amount, currency: code) }
    private var deals: [FreelanceDeal] { model.day.deals.filter { client == nil || $0.clientId == client } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Новая запись") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Pills(items: ["Доход", "Расход"], selected: $kind)

                    TextField("Сумма", text: $amount)
                        .keyboardType(.decimalPad)
                        .focused($typing)
                        .font(Typo.number(34)).foregroundStyle(Palette.ink)
                        .padding(.horizontal, Space.l).frame(height: 64)
                        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                    Pills(items: currencies.map { "\(Words.currency($0)) \($0)" }, selected: $currency)

                    VStack(spacing: 0) {
                        Menu {
                            Button("Без клиента") { client = nil; dealId = nil }
                            ForEach(model.day.clients) { c in
                                Button(c.name) {
                                    client = c.id
                                    if let d = dealId, model.day.deals.first(where: { $0.id == d })?.clientId != c.id {
                                        dealId = nil
                                    }
                                }
                            }
                        } label: {
                            pick("Клиент", model.day.clients.first { $0.id == client }?.name ?? "без клиента", first: true)
                        }
                        Menu {
                            Button("Без сделки") { dealId = nil }
                            ForEach(deals) { d in
                                Button(d.title) { dealId = d.id; client = d.clientId }
                            }
                        } label: {
                            pick("Сделка", model.day.deals.first { $0.id == dealId }?.title ?? "без сделки")
                        }
                        HStack {
                            Text("День").font(Typo.body).foregroundStyle(Palette.ink)
                            Spacer()
                            DatePicker("", selection: $date, displayedComponents: .date)
                                .labelsHidden()
                                .environment(\.locale, Locale(identifier: "ru_RU"))
                        }
                        .padding(.vertical, Space.s).frame(minHeight: 52)
                        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                    }
                    .padding(.horizontal, Space.l)
                    .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))

                    TextField("За что", text: $note, axis: .vertical)
                        .font(Typo.body).foregroundStyle(Palette.ink)
                        .padding(Space.l)
                        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))

                    InkButton(title: kind == 0 ? "Записать доход" : "Записать расход", action: save)
                        .disabled(value == nil)
                        .opacity(value == nil ? 0.4 : 1)
                }
                .padding(Space.edge)
            }
        }
        .onAppear {
            if let deal { client = deal.clientId; dealId = deal.id }
            if let d = Day.date(model.date) { date = d }
            typing = true
        }
    }

    private func pick(_ title: String, _ value: String, first: Bool = false) -> some View {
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

    private func save() {
        guard let value else { return }
        withAnimation(.snappy) {
            model.record(kind: kind == 0 ? "income" : "expense", amount: value, currency: code,
                         date: Day.string(from: date), client: client, deal: dealId, note: note)
        }
        dismiss()
    }
}

/// A new deal: its title, a client of the list or a new one, the stage, the
/// value.
struct NewDealSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var client: String?
    @State private var newClient = ""
    @State private var stage = 0
    @State private var value = ""
    @State private var currency = 0

    private var model: FreelanceModel { shell.freelance }
    private var currencies: [String] { freelanceCurrencies(shell) }
    private var code: String { currencies[min(currency, currencies.count - 1)] }
    private var ready: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && (client != nil || !newClient.trimmingCharacters(in: .whitespaces).isEmpty)
            && (value.isEmpty || FreelanceModel.parse(value, currency: code) != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Новая сделка") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    field("Что за работа", $title)

                    if !model.day.clients.isEmpty {
                        Menu {
                            Button("Новый клиент") { client = nil }
                            ForEach(model.day.clients) { c in Button(c.name) { client = c.id } }
                        } label: {
                            HStack {
                                Text("Клиент").font(Typo.body).foregroundStyle(Palette.ink)
                                Spacer()
                                Text(model.day.clients.first { $0.id == client }?.name ?? "новый")
                                    .font(Typo.body).foregroundStyle(Palette.ink2)
                                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.ink3)
                            }
                            .padding(.horizontal, Space.l).frame(minHeight: 52)
                            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                        }
                    }
                    if client == nil { field("Имя клиента", $newClient) }

                    Pills(items: FreelanceModel.openStages.map(FreelanceModel.stageTitle), selected: $stage)

                    TextField("Сумма сделки, если известна", text: $value)
                        .keyboardType(.decimalPad)
                        .font(Typo.row).foregroundStyle(Palette.ink)
                        .padding(.horizontal, Space.l).frame(height: 52)
                        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                    if !value.isEmpty {
                        Pills(items: currencies.map { "\(Words.currency($0)) \($0)" }, selected: $currency)
                    }

                    if let problem = model.problem {
                        Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)
                    }
                    if shell.offline {
                        Text("Сделка заводится сразу на сервере, без сети не выйдет.")
                            .font(Typo.meta).foregroundStyle(Palette.ink2)
                    }
                    InkButton(title: "Завести", busy: model.busy) {
                        Task {
                            let v = value.isEmpty ? nil : FreelanceModel.parse(value, currency: code)
                            if await model.createDeal(title: title, client: client, newClient: newClient,
                                                      stage: FreelanceModel.openStages[stage], value: v,
                                                      currency: v == nil ? nil : code) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(!ready || model.busy)
                    .opacity(ready ? 1 : 0.4)
                }
                .padding(Space.edge)
            }
        }
        .onAppear { client = model.day.clients.first?.id }
    }

    private func field(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .font(Typo.body).foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.l).frame(height: 52)
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }
}

/// A sheet's top line: its title and "Закрыть".
struct SheetBar: View {
    let title: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(title).font(Typo.section).foregroundStyle(Palette.ink)
            Spacer()
            Button("Закрыть", action: close)
                .font(Typo.callout).foregroundStyle(Palette.ink2)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, Space.edge).padding(.top, Space.m)
    }
}
