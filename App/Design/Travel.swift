import SwiftUI

/// Travel over the tab: the trip under way or the next ones, the day
/// counters, the documents that run out, the trips before; a tap opens a
/// trip.
struct TravelScreen: View {
    @Environment(Shell.self) private var shell
    @State private var open: TripItem?

    private var model: TravelModel { shell.travel }
    private var d: TravelModel.Snapshot { model.day }

    var body: some View {
        Page(title: "Поездки", back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                Placeholder(height: 120); Placeholder(height: 80)
            default:
                content
            }
        }
        .task { await model.reload() }
        .sheet(item: $open) { t in
            TripCard(trip: model.trips[t.id] ?? t)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
    }

    @ViewBuilder private var content: some View {
        if d.empty {
            EmptyBlock(text: "Поездок пока нет. У поездки есть план, сборы, контакты и моменты, а из пересечений границ считаются дни по странам.",
                       action: "Поездка") { shell.travelSheet = .trip }
        }
        ForEach(d.now + d.coming) { t in
            Button { open = t } label: { tile(t) }.buttonStyle(.plain)
        }

        if !d.counters.isEmpty {
            BlockTitle(title: "Дни по странам")
            Card {
                ForEach(Array(d.counters.enumerated()), id: \.element.id) { i, c in
                    Row(title: c.name, subtitle: TravelScreen.counterNote(c), first: i == 0) {
                        Text("\(c.used) из \(c.thresholdDays)").font(Typo.small).foregroundStyle(Palette.ink)
                    }
                }
            }
        }

        if !d.expiring.isEmpty {
            BlockTitle(title: "Документы")
            Card {
                ForEach(Array(d.expiring.enumerated()), id: \.element.id) { i, doc in
                    Row(title: TravelModel.documentKind(doc.kind) + (doc.holder.isEmpty ? "" : ", " + doc.holder),
                        subtitle: "до " + Words.dayLabel(doc.validUntil, today: model.date), first: i == 0) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(Palette.alert)
                    }
                }
            }
        }

        if !d.past.isEmpty {
            BlockTitle(title: "Были")
            Card {
                ForEach(Array(d.past.prefix(8).enumerated()), id: \.element.id) { i, t in
                    Button { open = t } label: {
                        Row(title: t.name, subtitle: TravelModel.dates(t), first: i == 0) {
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.ink3)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        BlockTitle(title: "Записать")
        Card {
            Button { shell.travelSheet = .crossing } label: {
                Row(title: "Пересечение границы", subtitle: "из них считаются дни по странам", first: true) {
                    Image(systemName: "plus").foregroundStyle(Palette.ink2)
                }
            }
            .buttonStyle(.plain)
            Button { shell.travelSheet = .document } label: {
                Row(title: "Документ", subtitle: "паспорт, виза, страховка со сроком") {
                    Image(systemName: "plus").foregroundStyle(Palette.ink2)
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// A trip ahead or under way: its name, when, the dates, packing, money.
    private func tile(_ t: TripItem) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(t.name).font(Typo.section).foregroundStyle(Palette.ink)
                Spacer()
                Text(TravelModel.when(t, date: model.date)).font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            Text(([TravelModel.dates(t)] + t.countries).joined(separator: " · "))
                .font(Typo.meta).foregroundStyle(Palette.ink2)
            if t.packing.total > 0 {
                HStack(spacing: Space.s) {
                    Text("Сборы \(t.packing.done) из \(t.packing.total)").font(Typo.meta).foregroundStyle(Palette.ink)
                    Progress(value: Double(t.packing.done) / Double(t.packing.total), tint: Palette.ink)
                }
            }
            if let m = TravelModel.money(t) {
                Text(m).font(Typo.meta).foregroundStyle(Palette.ink2)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    /// "осталось 76", "набрано: 241 из 183", "снова можно с 2 мар.".
    nonisolated static func counterNote(_ c: TravelCounter) -> String {
        if c.thresholdKind == "over" {
            return c.left <= 0 ? "порог пройден" : "до порога " + Words.plural(c.left, "день", "дня", "дней")
        }
        if c.left <= 0 {
            return c.reentry.map { "лимит исчерпан, снова с " + Words.dayLabel($0) } ?? "лимит исчерпан"
        }
        return "осталось " + Words.plural(c.left, "день", "дня", "дней")
    }
}

/// A trip open: warnings, the plan by day, packing, contacts, moments.
struct TripCard: View {
    @Environment(Shell.self) private var shell
    let trip: TripItem
    @State private var moment = ""
    @State private var place = ""
    @State private var adding: TravelSheet?

    private var model: TravelModel { shell.travel }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(trip.name).font(Typo.title).foregroundStyle(Palette.ink)
                    Text([TravelModel.dates(trip), TravelModel.when(trip, date: model.date)].joined(separator: " · "))
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                    if let m = TravelModel.money(trip) {
                        Text(m).font(Typo.meta).foregroundStyle(Palette.ink2)
                    }
                }

                ForEach(Array((trip.documentWarnings ?? []).enumerated()), id: \.offset) { _, w in
                    Label(TravelModel.warning(w), systemImage: "exclamationmark.triangle")
                        .font(Typo.meta).foregroundStyle(Palette.alert)
                }
                ForEach(Array((trip.allowed ?? []).enumerated()), id: \.offset) { _, a in
                    Text("\(a.rule): можно " + Words.plural(a.days, "день", "дня", "дней") + " подряд")
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }

                if let items = trip.items, !items.isEmpty {
                    BlockTitle(title: "План", trailing: "Добавить") { adding = .item(trip) }
                    Card {
                        ForEach(Array(items.sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }.enumerated()),
                                id: \.element.id) { i, p in
                            Row(leading: p.time.map(Day.clock), title: p.title, subtitle: planNote(p), first: i == 0) {
                                Image(systemName: icon(p.kind)).foregroundStyle(Palette.ink2)
                            }
                        }
                    }
                }

                if let pack = model.packing[trip.id], !pack.isEmpty {
                    BlockTitle(title: "Сборы", trailing: "\(pack.filter(\.done).count) из \(pack.count)")
                    Card {
                        ForEach(Array(pack.enumerated()), id: \.element.id) { i, t in
                            TaskRow(task: t, today: model.date, first: i == 0,
                                    toggle: { withAnimation(.snappy) { model.togglePacking(t, trip: trip.id) } },
                                    open: {})
                        }
                    }
                }

                if trip.items?.isEmpty ?? true {
                    BlockTitle(title: "План", trailing: "Добавить") { adding = .item(trip) }
                }
                if let contacts = trip.contacts, !contacts.isEmpty {
                    BlockTitle(title: "Контакты", trailing: "Добавить") { adding = .contact(trip) }
                    Card {
                        ForEach(Array(contacts.enumerated()), id: \.element.id) { i, c in
                            Row(title: c.name, subtitle: [c.role, c.phone, c.email].filter { !$0.isEmpty }
                                .joined(separator: " · "), first: i == 0) { EmptyView() }
                                .textSelection(.enabled)
                        }
                    }
                }

                if trip.contacts?.isEmpty ?? true {
                    BlockTitle(title: "Контакты", trailing: "Добавить") { adding = .contact(trip) }
                }
                BlockTitle(title: "Моменты")
                if let moments = trip.moments, !moments.isEmpty {
                    Card {
                        ForEach(Array(moments.enumerated()), id: \.element.id) { i, m in
                            Row(title: m.text, subtitle: ([Words.dayLabel(m.date, today: model.date)] + (m.place.isEmpty ? [] : [m.place]))
                                .joined(separator: " · "), first: i == 0) { EmptyView() }
                        }
                    }
                }
                VStack(spacing: Space.s) {
                    TextField("Что запомнилось сегодня", text: $moment, axis: .vertical)
                    TextField("Где", text: $place)
                        .foregroundStyle(Palette.ink2)
                }
                .font(Typo.body).foregroundStyle(Palette.ink)
                .padding(Space.l)
                .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                if !moment.trimmingCharacters(in: .whitespaces).isEmpty {
                    InkButton(title: "Записать момент") {
                        withAnimation(.snappy) { model.addMoment(to: trip.id, text: moment, place: place) }
                        moment = ""
                        place = ""
                    }
                }
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
        .task { await model.open(trip) }
        .sheet(item: $adding) { s in
            TravelSheetView(sheet: s)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationBackground(Palette.paper)
        }
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "flight": "airplane"
        case "stay": "bed.double"
        case "booking": "ticket"
        default: "note.text"
        }
    }

    /// "27 нояб. · до 3 дек. · KC 0157".
    private func planNote(_ p: TripItem.PlanItem) -> String {
        var parts = [Words.dayLabel(p.date, today: model.date)]
        if let end = p.endDate { parts.append("до " + Words.dayLabel(end, today: model.date)) }
        if !p.reference.isEmpty { parts.append(p.reference) }
        if !p.note.isEmpty { parts.append(p.note) }
        return parts.joined(separator: " · ")
    }
}
